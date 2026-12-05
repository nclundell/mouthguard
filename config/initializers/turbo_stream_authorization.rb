module TurboStreamAuthorization
  def subscribed
    stream_name = verified_stream_name_from_params
    private_notification = stream_name&.start_with?("notifications:")
    can_subscribe = current_user && (!private_notification || stream_name == "notifications:#{current_user.id}")
    if stream_name.present? && (can_subscribe || (!private_notification && stream_name == "scoreboard_games"))
      stream_from stream_name
    else
      reject
    end
  end
end

Rails.application.config.to_prepare do
  Turbo::StreamsChannel.prepend(TurboStreamAuthorization) unless Turbo::StreamsChannel.ancestors.include?(TurboStreamAuthorization)
end
