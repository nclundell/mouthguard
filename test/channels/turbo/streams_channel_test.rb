require "test_helper"

class Turbo::StreamsChannelTest < ActionCable::Channel::TestCase
  tests Turbo::StreamsChannel

  test "repeated preparation does not stack stream authorization modules" do
    Rails.application.reloader.prepare!
    Rails.application.reloader.prepare!

    assert_equal 1, Turbo::StreamsChannel.ancestors.count { |ancestor| ancestor == TurboStreamAuthorization }
  end

  test "guest receives public scoreboard updates" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "scoreboard_games" ])

    assert subscription.confirmed?
    assert_has_stream "scoreboard_games"
    assert_broadcast_on "scoreboard_games", "<turbo-stream action='replace'></turbo-stream>" do
      ActionCable.server.broadcast "scoreboard_games", "<turbo-stream action='replace'></turbo-stream>"
    end
  end

  test "guest cannot subscribe to other signed streams" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "private:user" ])

    assert subscription.rejected?
    assert_no_streams
  end

  test "guest cannot subscribe to the games stream" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "games" ])

    assert subscription.rejected?
    assert_no_streams
  end

  test "guest cannot subscribe to the former public stream" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "dashboard_games" ])

    assert subscription.rejected?
    assert_no_streams
  end

  test "guest cannot subscribe to Threads game updates" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "threads_games" ])

    assert subscription.rejected?
    assert_no_streams
  end

  test "guest cannot subscribe to signed comments streams" do
    stub_connection(current_user: nil)
    [ "threads_comments", "game_comments_123" ].each do |stream|
      subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ stream ])
      assert subscription.rejected?
      assert_no_streams
    end
  end

  test "guest cannot subscribe with an invalid signature" do
    stub_connection(current_user: nil)
    subscribe signed_stream_name: "scoreboard_games"

    assert subscription.rejected?
    assert_no_streams
  end

  test "signed-in user can subscribe to threads comments stream" do
    stub_connection(current_user: users(:one))
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "threads_comments" ])

    assert subscription.confirmed?
    assert_has_stream "threads_comments"
  end

  test "notification subscriptions require the matching authenticated recipient" do
    signed = Turbo::StreamsChannel.signed_stream_name(CommentMention.notification_stream_for(users(:one)))
    stream = Turbo::StreamsChannel.verified_stream_name(signed)

    stub_connection(current_user: nil)
    subscribe signed_stream_name: signed
    assert subscription.rejected?
    assert_no_streams

    stub_connection(current_user: users(:two))
    subscribe signed_stream_name: signed
    assert subscription.rejected?
    assert_no_streams

    stub_connection(current_user: users(:one))
    subscribe signed_stream_name: signed
    assert subscription.confirmed?
    assert_has_stream stream
  end

  test "signed-in user can subscribe to Threads game updates" do
    stub_connection(current_user: users(:one))
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "threads_games" ])

    assert subscription.confirmed?
    assert_has_stream "threads_games"
  end

  test "signed-in user can still subscribe to game streams" do
    stub_connection(current_user: users(:one))
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ "games" ])

    assert subscription.confirmed?
    assert_has_stream "games"

    game = Game.create!(cfbd_id: 92_014)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ game ])

    assert subscription.confirmed?
    assert_has_stream game.to_gid_param
  end
end
