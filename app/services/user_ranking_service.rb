class UserRankingService
  def self.call(season: Current.season)
    new(season: season).call
  end

  def initialize(season:)
    @season = season
    @users = User.select(:id, :display_name, :first_name, :last_name)
  end

  def call
    set_statuses!
    set_winners!

    ranked_users
  end

  private

  def set_statuses!
    @ranked_users = ranked_users.map do |user|
      difference = picks_difference(user)
      status = if user[:rank] == 1 || user[:score] + difference >= leader_points
        "can_win"
      elsif user[:score] + open_game_ids.size >= leader_points
        "requires_changes"
      else
        "eliminated"
      end
      user.merge(status: status)
    end
  end

  def set_winners!
    return ranked_users if contenders.empty?
    return ranked_users if ranked_users.any? { |user| user[:status] == "requires_changes" }

    contenders.each do |user|
      user[:status] = "winner"
    end if contenders.one? || tied_leaders_with_matching_picks?
  end

  def contenders
    @contenders ||= ranked_users.select { |user| user[:status] == "can_win" }
  end

  def leader
    @leader ||= ranked_users.first
  end

  def leader_points
    @leader_points ||= leader&.fetch(:score, 0) || 0
  end

  def open_game_ids
    @open_game_ids ||= Game.where(season: @season).open
        .where(completed: [ false, nil ])
        .where("status IS NULL OR status != ?", "completed").pluck(:id)
  end

  def open_game_picks(user)
    open_game_ids.map { |game_id| picks_for[[ user[:user_id], game_id ]] }
  end

  def picks_for
    @picks_for ||= Pick.where(game_id: open_game_ids).pluck(:user_id, :game_id, :team_id)
        .to_h { |user_id, game_id, team_id| [ [ user_id, game_id ], team_id ] }
  end

  def points_for
    @points_for ||= Pick.correct.joins(:game).where(games: { season: @season }).group(:user_id).count
  end

  def picks_difference(user)
    open_game_ids.count do |game_id|
      user_pick = picks_for[[ user[:user_id], game_id ]]
      leader_pick = picks_for[[ leader[:user_id], game_id ]]
      user_pick.present? && user_pick != leader_pick
    end
  end

  def ranked_users
    return @ranked_users if @ranked_users

    previous_points = nil
    rank = 0

    scored_users = @users.map { |user| [ user, points_for.fetch(user.id, 0) ] }
    sorted_users = scored_users.sort_by { |user, score| [ -score, user.name.downcase, user.id ] }

    @ranked_users = sorted_users.each_with_index.map do |(user, score), index|
      rank = index + 1 unless score == previous_points
      previous_points = score
      { user_id: user.id, score: score, rank: rank }
    end
  end

  def tied_leaders_with_matching_picks?
    return false unless leader_points.positive? && contenders.all? { |user| user[:rank] == 1 }

    contenders.map { |user| open_game_picks(user) }.uniq.one?
  end
end
