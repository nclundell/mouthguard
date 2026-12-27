class Pick < ApplicationRecord
  belongs_to :game
  belongs_to :user
  belongs_to :team, optional: true

  validate :team_plays_in_game

  scope :correct, -> { joins(:game).merge(Game.by_start).where(correct: true) }
  scope :locked, -> { joins(:game).merge(Game.locked.current.by_start) }
  scope :open, -> { joins(:game).merge(Game.open.current.by_start) }

  def locked?
    game.locked?
  end

  def open?
    game.open?
  end

  private

  def team_plays_in_game
    return if team_id.nil? || game.nil?
    return if [ game.home_id, game.away_id ].compact.include?(team_id)

    errors.add(:team, "must be playing in the game")
  end
end
