class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :picks, dependent: :destroy
  has_many :comments, dependent: :destroy
  has_many :comment_mentions, dependent: :destroy
  has_one_attached :avatar

  normalizes :email_address, with: ->(e) { e.strip.downcase }
  validates :email_address, presence: true, uniqueness: true
  validates :email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :first_name, :last_name, presence: true

  def name
    return display_name unless display_name.blank?

    [ first_name, last_name ].join(" ").strip.presence || "Player"
  end

  def mention_handle
    email_address.split("@", 2).first
  end

  def mention_name
    display_name.presence || [ first_name, last_name ].compact.join(" ").presence || mention_handle
  end

  def full_picks
    picks.joins(:game)
    .merge(Game.current)
    .includes(game: [ :away, :home ])
    .order("games.start", "games.id")
  end

  def seed_picks
    Game.current.each { |game| picks.find_or_create_by(game: game) }
  end
end
