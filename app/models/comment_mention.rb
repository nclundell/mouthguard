class CommentMention < ApplicationRecord
  belongs_to :comment
  belongs_to :user

  scope :active, -> { where(dismissed_at: nil) }
  scope :unread, -> { active.where(read_at: nil) }
end
