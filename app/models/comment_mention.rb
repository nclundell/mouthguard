class CommentMention < ApplicationRecord
  belongs_to :comment
  belongs_to :user

  scope :active, -> { where(dismissed_at: nil) }
  scope :unread, -> { active.where(read_at: nil) }

  after_create_commit :broadcast_notification

  def self.notification_stream_for(user)
    [ "notifications", user.id ]
  end

  def mark_read_and_dismissed!
    with_lock do
      raise ActiveRecord::RecordNotFound if dismissed_at?

      now = Time.current
      update!(read_at: read_at || now, dismissed_at: now)
    end
  end

  private

  def broadcast_notification
    broadcast_replace_later_to self.class.notification_stream_for(user), target: "notifications_menu",
      attributes: { "data-notification-refresh": "" },
      partial: "layouts/notifications_menu", locals: { user: user, season: Current.season }
  end
end
