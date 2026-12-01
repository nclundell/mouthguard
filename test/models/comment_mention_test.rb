require "test_helper"
require "turbo/broadcastable/test_helper"

class CommentMentionTest < ActiveSupport::TestCase
  include Turbo::Broadcastable::TestHelper
  include ActiveJob::TestHelper

  test "committed mention queues a recipient-only bell refresh rendered without Current" do
    recipient = users(:one)
    other = users(:two)
    other_mention = Comment.create!(user: other, body: "Other").comment_mentions.create!(user: other)
    clear_enqueued_jobs
    comment = Comment.new(user: other, body: "Mention")
    mention = comment.comment_mentions.build(user: recipient)
    stream = CommentMention.notification_stream_for(recipient)
    other_stream = CommentMention.notification_stream_for(other)

    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob) do
      assert_turbo_stream_broadcasts(stream, count: 0) do
        comment.save!
      end
    end

    streams = capture_turbo_stream_broadcasts(stream) do
      assert_turbo_stream_broadcasts(other_stream, count: 0) do
        Current.set(session: nil) do
          assert_nil Current.user
          perform_enqueued_jobs(only: Turbo::Streams::ActionBroadcastJob)
        end
      end
    end

    update = streams.sole
    assert_equal "replace", update["action"]
    assert_equal "notifications_menu", update["target"]
    assert_not_nil update["data-notification-refresh"]
    menu = update.at_css("template details#notifications_menu[data-unread-count='1']")
    assert menu
    assert_nil menu["open"]
    assert menu.at_css("summary[aria-label='Notifications, 1 unread'] [data-notifications-badge]")
    assert menu.at_css("li#bell_comment_mention_#{mention.id}")
    assert_nil menu.at_css("li#bell_comment_mention_#{other_mention.id}")
  end

  test "rolled back mention does not broadcast" do
    comment = Comment.create!(user: users(:two), body: "Mention")
    stream = CommentMention.notification_stream_for(users(:one))

    assert_no_enqueued_jobs(only: Turbo::Streams::ActionBroadcastJob) do
      CommentMention.transaction do
        comment.comment_mentions.create!(user: users(:one))
        raise ActiveRecord::Rollback
      end
    end
    assert_empty comment.comment_mentions.reload
  end

  test "opening an unread mention records the same read and dismissal time" do
    mention = create_mention

    mention.mark_read_and_dismissed!

    assert_not_nil mention.reload.read_at
    assert_equal mention.read_at, mention.dismissed_at
  end

  test "opening a previously read mention preserves its original read time" do
    mention = create_mention
    mention.update!(read_at: 1.hour.ago)
    read_at = mention.reload.read_at

    mention.mark_read_and_dismissed!

    assert_equal read_at, mention.reload.read_at
    assert_not_nil mention.dismissed_at
  end

  test "opening a mention dismissed after lookup does not change its timestamps" do
    mention = create_mention
    stale_mention = CommentMention.find(mention.id)
    mention.update!(dismissed_at: 1.minute.ago)
    dismissed_at = mention.reload.dismissed_at

    assert_raises(ActiveRecord::RecordNotFound) { stale_mention.mark_read_and_dismissed! }

    assert_nil mention.reload.read_at
    assert_equal dismissed_at, mention.dismissed_at
  end

  private

  def create_mention
    comment = Comment.create!(user: users(:two), body: "Mention")
    comment.comment_mentions.create!(user: users(:one))
  end
end
