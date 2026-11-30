require "test_helper"

class CommentMentionTest < ActiveSupport::TestCase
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
