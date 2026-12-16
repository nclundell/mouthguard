class CommentMentionsJob < ApplicationJob
  self.enqueue_after_transaction_commit = true
  BATCH_SIZE = 100
  retry_on ActiveJob::EnqueueError, wait: 5.seconds, attempts: 5
  after_discard do |job, error|
    comment = Comment.find_by(id: job.arguments.first)
    comment&.refresh_comments_feed if error.is_a?(ActiveJob::EnqueueError)
  end

  def perform(comment_id, recipient_ids, mention_all, mention_here = false, after_user_id = nil)
    comment = Comment.find_by(id: comment_id)
    return unless comment

    recipients = mention_all ? User.all : User.where(id: recipient_ids)
    if mention_here && !mention_all
      commenters = Comment.where(season: comment.season, game_id: comment.game_id)
        .where("comments.created_at < :time OR (comments.created_at = :time AND comments.id < :id)",
          time: comment.created_at, id: comment.id).select(:user_id)
      recipients = recipients.or(User.where(id: commenters))
    end
    recipients = recipients.where.not(id: comment.user_id)
    recipients = recipients.where("users.id > ?", after_user_id) if after_user_id
    users = recipients.order(:id).limit(BATCH_SIZE + 1).to_a
    users.first(BATCH_SIZE).each do |user|
      comment.comment_mentions.create_or_find_by!(user_id: user.id)
    end
    if users.size > BATCH_SIZE
      enqueued = self.class.perform_later(comment_id, recipient_ids, mention_all, mention_here, users[BATCH_SIZE - 1].id)
      raise ActiveJob::EnqueueError, "Could not enqueue comment mention continuation" unless enqueued
    else
      comment.refresh_comments_feed
    end
  end
end
