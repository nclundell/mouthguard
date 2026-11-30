class CommentMention < ApplicationRecord
  belongs_to :comment
  belongs_to :user

  scope :active, -> { where(dismissed_at: nil) }
  scope :unread, -> { active.where(read_at: nil) }

  def mark_read_and_dismissed!
    with_lock do
      raise ActiveRecord::RecordNotFound if dismissed_at?

      now = Time.current
      update!(read_at: read_at || now, dismissed_at: now)
    end
  end
end
