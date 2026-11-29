class NotificationsController < ApplicationController
  PER_PAGE = 25

  def index
    scope = Current.user.comment_mentions.active
    @total_pages = [ (scope.count + PER_PAGE - 1) / PER_PAGE, 1 ].max
    page = params[:page]
    @page = (page.is_a?(String) && page.match?(/\A[0-9]+\z/) ? page.to_i : 1).clamp(1, @total_pages)
    @notifications = scope.includes(comment: :user).order(id: :desc)
      .offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def open
    notification = Current.user.comment_mentions.active.find(params[:id])
    comment = notification.comment
    if comment.season != Current.season
      return redirect_to notifications_path, notice: "This mention is from an archived season and cannot be viewed."
    end

    scope = Comment.current.where(game_id: comment.game_id)
    newer = scope.where("comments.created_at > :time OR (comments.created_at = :time AND comments.id > :id)",
      time: comment.created_at, id: comment.id).count
    path = comment.game_id ? game_path(comment.game_id, page: newer / 25 + 1) : threads_path(page: newer / 25 + 1)
    redirect_to "#{path}#comment_#{comment.id}"
  end

  def dismiss
    notification = Current.user.comment_mentions.active.find(params[:id])
    notification.update!(dismissed_at: Time.current)
    redirect_back fallback_location: notifications_path, allow_other_host: false, notice: "Notification dismissed."
  end

  def dismiss_all
    Current.user.comment_mentions.active.update_all(dismissed_at: Time.current)
    redirect_back fallback_location: notifications_path, allow_other_host: false, notice: "Notifications dismissed."
  end
end
