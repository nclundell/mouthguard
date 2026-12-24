class UserRankingService
  class << self
    def call(season: Current.season)
      users = User.select(:id, :display_name, :first_name, :last_name)
      open_game_ids = open_game_ids_for(season: season)
      picks = picks_for(open_game_ids)
      points = points_for(season: season)

      ranked_users_with_statuses(users, points, open_game_ids, picks)
    end

    private

    def open_game_ids_for(season:)
      Game.where(season: season).open
          .where(completed: [ false, nil ])
          .where("status IS NULL OR status != ?", "completed").pluck(:id)
    end

    def picks_for(open_game_ids)
      Pick.where(game_id: open_game_ids).pluck(:user_id, :game_id, :team_id)
          .to_h { |user_id, game_id, team_id| [ [ user_id, game_id ], team_id ] }
    end

    def points_for(season:)
      Pick.correct.joins(:game).where(games: { season: season }).group(:user_id).count
    end

    def ranked_users(users, points)
      previous_points = nil
      rank = 0

      scored_users = users.map { |user| [ user, points.fetch(user.id, 0) ] }
      sorted_users = scored_users.sort_by { |user, score| [ -score, user.name.downcase, user.id ] }

      sorted_users.each_with_index.map do |(user, score), index|
        rank = index + 1 unless score == previous_points
        previous_points = score
        { user_id: user.id, score: score, rank: rank }
      end
    end

    def ranked_users_with_statuses(users, points, open_game_ids, picks)
      viable_count = 0
      all_viable_ranked_first = true
      tied_leader_picks_match = true
      first_leader_picks = nil
      ranked_users = ranked_users(users, points)
      leader = ranked_users.first
      leader_id = leader&.fetch(:user_id)
      leader_points = leader&.fetch(:score, 0) || 0

      results = ranked_users.map do |ranked_user|
        user_picks = []
        differences = open_game_ids.count do |game_id|
          user_pick = picks[[ ranked_user[:user_id], game_id ]]
          leader_pick = picks[[ leader_id, game_id ]]

          user_picks << user_pick
          user_pick.presence && user_pick != leader_pick
        end

        if ranked_user[:rank] == 1 || ranked_user[:score] + differences > leader_points
          status = "Can win"
          viable_count += 1
          all_viable_ranked_first &&= ranked_user[:rank] == 1
          if ranked_user[:rank] == 1
            first_leader_picks ||= user_picks
            tied_leader_picks_match &&= user_picks == first_leader_picks
          end
        else
          status = "Eliminated"
        end
        ranked_user.merge(status: status)
      end

      winners_determined = leader_points.positive? && all_viable_ranked_first && tied_leader_picks_match

      results.each do |result|
        result[:status] = "Winner" if result[:status] == "Can win"
      end if viable_count == 1 || winners_determined

      results
    end
  end
end
