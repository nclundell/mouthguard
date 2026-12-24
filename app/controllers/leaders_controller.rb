class LeadersController < ApplicationController
  def index
    @season = Current.season
    rankings = UserRankingService.call(season: @season)
    users = User.where(id: rankings.map { |row| row[:user_id] })
                .includes(avatar_attachment: :blob).index_by(&:id)
    @leaders = rankings.filter_map do |row|
      user = users[row[:user_id]]
      row.except(:user_id).merge(user: user) if user
    end
  end
end
