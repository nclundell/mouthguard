class CommentMentionsController < ApplicationController
  def unread
    ids = Array(params[:comment_ids]).first(100).filter_map { |id| Integer(id, exception: false) }
    comment_ids = Current.user.comment_mentions.unread.joins(:comment).merge(Comment.current)
      .where(comment_id: ids).distinct.pluck(:comment_id)
    render json: comment_ids
  end

  def read
    Current.user.comment_mentions.unread.joins(:comment).merge(Comment.current).where(comment_id: params[:id])
      .update_all(read_at: Time.current)
    head :no_content
  end
end
