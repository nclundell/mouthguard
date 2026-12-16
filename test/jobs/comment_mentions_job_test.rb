require "test_helper"
require "turbo/broadcastable/test_helper"

class CommentMentionsJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Turbo::Broadcastable::TestHelper

  test "new mentions refresh only the relevant shared feed after they exist" do
    game = Game.create!(cfbd_id: 87_007)
    threads_comment = Comment.create!(user: users(:one), body: "@two")
    game_comment = Comment.create!(user: users(:one), game: game, body: "@two")

    threads = capture_turbo_stream_broadcasts("threads_comments") do
      assert_turbo_stream_broadcasts "game_comments_#{game.id}", count: 0 do
        CommentMentionsJob.perform_now(threads_comment.id, [ users(:two).id ], false)
      end
    end
    assert_equal [ users(:two).id ], threads_comment.comment_mentions.pluck(:user_id)
    assert_equal [ "replace" ], threads.map { |stream| stream["action"] }
    assert_equal "comments_feed", threads.sole["target"]
    assert threads.sole.at_css("template li#comment_#{threads_comment.id}[data-comment-id='#{threads_comment.id}']")
    assert_not_includes threads.sole.to_html, "notification"

    streams = capture_turbo_stream_broadcasts("game_comments_#{game.id}") do
      assert_turbo_stream_broadcasts "threads_comments", count: 0 do
        CommentMentionsJob.perform_now(game_comment.id, [ users(:two).id ], false)
      end
    end
    assert_equal [ users(:two).id ], game_comment.comment_mentions.pluck(:user_id)
    assert_equal [ "replace" ], streams.map { |stream| stream["action"] }
    assert_equal "comments_feed", streams.sole["target"]
    assert streams.sole.at_css("template li#comment_#{game_comment.id}")
    assert_turbo_stream_broadcasts "game_comments_#{game.id}", count: 1 do
      CommentMentionsJob.perform_now(game_comment.id, [ users(:two).id ], false)
    end
  end

  test "fans out to all users except the author and deduplicates individual selections and retries" do
    comment = Comment.create!(user: users(:one), body: "@all and @two")
    third = User.create!(email_address: "third@example.com", password: "password",
      first_name: "Third", last_name: "Player")

    2.times { CommentMentionsJob.perform_now(comment.id, [ users(:two).id, users(:one).id ], true) }

    assert_equal [ users(:two).id, third.id ].sort,
      comment.comment_mentions.pluck(:user_id).sort
    assert_equal 2, comment.comment_mentions.count
  end

  test "@all fans out in bounded batches and retries still queue the continuation" do
    comment = Comment.create!(user: users(:one), body: "@all")
    102.times do |index|
      User.create!(email_address: "batch-#{index}@example.com", password: "password",
        first_name: "Batch", last_name: "Player")
    end
    expected_ids = User.where.not(id: comment.user_id).order(:id).pluck(:id)

    assert_turbo_stream_broadcasts "threads_comments", count: 0 do
      assert_enqueued_jobs 1, only: CommentMentionsJob do
        CommentMentionsJob.perform_now(comment.id, [ users(:two).id ], true)
      end
    end
    assert_equal 100, comment.comment_mentions.count
    assert_equal expected_ids.first(100), comment.comment_mentions.order(:user_id).pluck(:user_id)
    assert_enqueued_with(job: CommentMentionsJob,
      args: [ comment.id, [ users(:two).id ], true, false, expected_ids[99] ])

    assert_enqueued_jobs 1, only: CommentMentionsJob do
      CommentMentionsJob.perform_now(comment.id, [ users(:two).id ], true)
    end
    assert_equal 100, comment.comment_mentions.count
    assert_turbo_stream_broadcasts "threads_comments", count: 2 do
      perform_enqueued_jobs(only: CommentMentionsJob)
    end

    assert_equal expected_ids, comment.comment_mentions.order(:user_id).pluck(:user_id)
    assert_equal expected_ids.size, comment.comment_mentions.count
    assert_not_includes comment.comment_mentions.pluck(:user_id), comment.user_id
    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      CommentMentionsJob.perform_now(comment.id, [ users(:two).id ], true, false, expected_ids[99])
    end
    assert_equal expected_ids, comment.comment_mentions.order(:user_id).pluck(:user_id)
  end

  test "a terminal retry refreshes the feed even when mentions already exist" do
    comment = Comment.create!(user: users(:one), body: "@two")
    assert_turbo_stream_broadcasts "threads_comments", count: 2 do
      2.times { CommentMentionsJob.perform_now(comment.id, [ users(:two).id ], false) }
    end
    assert_equal 1, comment.comment_mentions.count
  end

  test "a failed continuation enqueue schedules a retry without refreshing the feed" do
    comment = Comment.create!(user: users(:one), body: "@all")
    now = Time.current
    User.insert_all!(101.times.map do |index|
      { email_address: "retry-#{index}@example.com", password_digest: users(:two).password_digest,
        first_name: "Retry", last_name: index.to_s, created_at: now, updated_at: now }
    end)

    CommentMentionsJob.define_singleton_method(:perform_later) { |*| false }
    begin
      assert_turbo_stream_broadcasts "threads_comments", count: 0 do
        assert_enqueued_jobs 1, only: CommentMentionsJob do
          CommentMentionsJob.perform_now(comment.id, [], true)
        end
      end
    ensure
      CommentMentionsJob.singleton_class.remove_method(:perform_later)
    end
    assert_equal 100, comment.comment_mentions.count
    assert_enqueued_with(job: CommentMentionsJob, args: [ comment.id, [], true ])
    perform_enqueued_jobs(only: CommentMentionsJob, at: 10.seconds.from_now)
    assert_enqueued_jobs 1, only: CommentMentionsJob
    assert_turbo_stream_broadcasts "threads_comments", count: 1 do
      perform_enqueued_jobs(only: CommentMentionsJob)
    end
    assert_equal 102, comment.comment_mentions.count
  end

  test "exhausted continuation retries refresh the feed for already saved mentions" do
    comment = Comment.create!(user: users(:one), body: "@all")
    comment.comment_mentions.create!(user: users(:two))
    now = Time.current
    User.insert_all!(101.times.map do |index|
      { email_address: "exhaust-#{index}@example.com", password_digest: users(:two).password_digest,
        first_name: "Exhaust", last_name: index.to_s, created_at: now, updated_at: now }
    end)
    job = CommentMentionsJob.new(comment.id, [], true)
    job.exception_executions = { "[ActiveJob::EnqueueError]" => 4 }

    CommentMentionsJob.define_singleton_method(:perform_later) { |*| false }
    begin
      streams = capture_turbo_stream_broadcasts("threads_comments") do
        assert_raises(ActiveJob::EnqueueError) { job.perform_now }
      end
      assert_equal "comments_feed", streams.sole["target"]
    ensure
      CommentMentionsJob.singleton_class.remove_method(:perform_later)
    end
    assert_equal 100, comment.comment_mentions.count
  end

  test "bounds each batch and continues through the union of selected and @here recipients" do
    now = Time.current
    users_to_create = 105.times.map do |number|
      { email_address: "batch-#{number}@example.com", password_digest: users(:two).password_digest,
        first_name: "Batch", last_name: number.to_s, created_at: now, updated_at: now }
    end
    User.insert_all!(users_to_create)
    batch_users = User.where(email_address: users_to_create.map { |attributes| attributes[:email_address] }).order(:id).to_a
    Comment.create!(user: batch_users.last, body: "Earlier")
    comment = Comment.create!(user: users(:one), body: "@here")
    selected_ids = [ users(:one).id, users(:two).id ] + batch_users.first(104).map(&:id)
    expected_ids = ([ users(:two).id ] + batch_users.map(&:id)).sort

    CommentMentionsJob.perform_now(comment.id, selected_ids, false, true)

    assert_equal 100, comment.comment_mentions.count
    assert_not_includes comment.comment_mentions.pluck(:user_id), batch_users.last.id
    assert_enqueued_with(job: CommentMentionsJob,
      args: [ comment.id, selected_ids, false, true, batch_users[98].id ])

    CommentMentionsJob.perform_now(comment.id, selected_ids, false, true)
    assert_equal 100, comment.comment_mentions.count
    perform_enqueued_jobs(only: CommentMentionsJob)
    assert_equal expected_ids, comment.comment_mentions.pluck(:user_id).sort
    assert_equal 106, comment.comment_mentions.count
    assert_not_includes comment.comment_mentions.pluck(:user_id), users(:one).id
  end

  test "multiple individually selected recipients are all notified" do
    third = User.create!(email_address: "third-individual@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    comment = Comment.create!(user: users(:one), body: "@two @third")

    CommentMentionsJob.perform_now(comment.id, [ users(:two).id, third.id ], false)

    assert_equal [ users(:two).id, third.id ].sort, comment.comment_mentions.pluck(:user_id).sort
  end

  test "individual selections exclude the sender, and missing comments or users do not create mentions" do
    comment = Comment.create!(user: users(:one), body: "@one and @two")
    CommentMentionsJob.perform_now(comment.id, [ users(:one).id, users(:two).id, -1 ], false)
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)
    assert_no_difference "CommentMention.count" do
      CommentMentionsJob.perform_now(-1, [ users(:one).id ], true)
    end
  end

  test "@here on Threads only notifies current-season Threads commenters other than the author" do
    old = Comment.create!(user: users(:two), body: "Old Threads")
    old.update_column(:season, Current.season - 1)
    Comment.create!(user: users(:two), game: Game.create!(cfbd_id: 87_001), body: "Game only")
    Comment.create!(user: users(:one), body: "My earlier post")
    comment = Comment.create!(user: users(:one), body: "@here")

    CommentMentionsJob.perform_now(comment.id, [ users(:one).id ], false, true)
    assert_empty comment.comment_mentions

    current = Comment.create!(user: users(:two), body: "Current Threads")
    current.update_column(:created_at, comment.created_at - 1.minute)
    2.times { CommentMentionsJob.perform_now(comment.id, [ users(:one).id ], false, true) }
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)

    later = User.create!(email_address: "later@example.com", password: "password",
      first_name: "Later", last_name: "Player")
    Comment.create!(user: later, body: "After the mention")
    CommentMentionsJob.perform_now(comment.id, [], false, true)
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)
  end

  test "@here in a game only notifies that game's current-season commenters" do
    game = Game.create!(cfbd_id: 87_002)
    other_game = Game.create!(cfbd_id: 87_003)
    old = Comment.create!(user: users(:two), game: game, body: "Old game post")
    old.update_column(:season, Current.season - 1)
    Comment.create!(user: users(:two), game: other_game, body: "Other game post")
    Comment.create!(user: users(:one), game: game, body: "Self post")
    comment = Comment.create!(user: users(:one), game: game, body: "@here")

    CommentMentionsJob.perform_now(comment.id, [], false, true)
    assert_empty comment.comment_mentions

    current = Comment.create!(user: users(:two), game: game, body: "Same game post")
    current.update_column(:created_at, comment.created_at - 1.minute)
    2.times { CommentMentionsJob.perform_now(comment.id, [], false, true) }
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)
  end
end
