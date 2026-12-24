require "test_helper"

class ThreadsGameStripTest < ActionDispatch::IntegrationTest
  test "Threads links every current-season game and distinguishes live, upcoming, and final" do
    live = create_game("Live bowl", start: 1.hour.ago, status: "in_progress", period: "2", clock: "04:12")
    upcoming = create_game("Upcoming bowl", start: 1.day.from_now)
    unscheduled = create_game("TBD bowl")
    completed = create_game("Completed bowl", start: 1.day.ago, completed: true)
    status_completed = create_game("Status final bowl", start: 2.days.ago, status: "completed")
    other_season = create_game("Other season bowl", season: Current.season - 1)
    Comment.create!(user: users(:one), game: upcoming, body: "First")
    3.times { |i| Comment.create!(user: users(:one), game: completed, body: "Final #{i}") }
    old = Comment.create!(user: users(:one), game: completed, body: "Old")
    old.update_column(:season, Current.season - 1)
    Comment.create!(user: users(:one), body: "General")
    sign_in_as users(:one)

    get threads_path

    assert_response :success
    assert_select "main > h1", text: "Trash Talk", count: 0
    assert_select "main > section#comments > .comments-header > h1#comments-heading", text: "Trash Talk", count: 1
    assert_select "section[aria-labelledby=threads-games-heading] > div.overflow-x-clip > div.overflow-x-auto" do
      assert_select "a[data-game-status]" do |cards|
        assert_equal [ status_completed, completed, live, upcoming, unscheduled ].map { |game| game_path(game) },
                     cards.map { |card| card["href"] }
        assert_equal %w[final final live upcoming upcoming], cards.map { |card| card["data-game-status"] }
        assert_equal [ game_path(live) ], cards.select { |card| card["data-featured"] == "true" }.map { |card| card["href"] }
      end
    end
    assert_select "section[aria-labelledby=threads-games-heading] a[href=?]", game_path(other_season), count: 0
    assert_select "a[href=?][data-game-status=live].bg-pine-100 span.font-bold.text-pine-700", game_path(live), text: "0 comments"
    assert_select "a[href=?][data-game-status=upcoming].bg-white span", game_path(upcoming), text: "1 comment"
    assert_select "a[href=?][data-game-status=upcoming] span", game_path(unscheduled), text: "0 comments"
    [ completed, status_completed ].each do |game|
      assert_select "a[href=?][data-game-status=final].border-neutral-300.bg-white:not(.opacity-60)",
        game_path(game) do
        assert_select "h3.text-pine-950", text: game.notes
        assert_select "span.font-bold.text-neutral-600", text: game == completed ? "3 comments" : "0 comments"
      end
    end
  end

  test "Threads keeps a slate of finals in kickoff order ahead of live and upcoming games" do
    finals = 5.times.map { |i| create_game("Final #{i}", start: (5 - i).days.ago, completed: true) }
    upcoming = create_game("Upcoming", start: 2.hours.from_now)
    live = create_game("Live", start: 1.hour.ago, status: "in_progress")
    tied = create_game("Tied kickoff", start: upcoming.start)
    tbd = create_game("TBD")
    sign_in_as users(:one)

    get threads_path

    assert_select "[aria-label='Season games'] > a" do |cards|
      assert_equal [ *finals, live, upcoming, tied, tbd ].map { |game| game_path(game) },
                   cards.map { |card| card["href"] }
    end
  end

  test "Threads marks the earliest live game without changing card order" do
    later = create_game("Later live", start: 1.hour.ago, status: "in_progress")
    earlier = create_game("Earlier live", start: 2.hours.ago, status: "in_progress")
    upcoming = create_game("Upcoming", start: 1.day.from_now)
    final = create_game("Final", start: 3.hours.ago, status: "completed")
    sign_in_as users(:one)

    get threads_path

    assert_select "[aria-label='Season games'] > a" do |cards|
      assert_equal [ final, earlier, later, upcoming ].map { |game| game_path(game) }, cards.map { |card| card["href"] }
      assert_equal [ game_path(earlier) ], cards.select { |card| card["data-featured"] == "true" }.map { |card| card["href"] }
    end
  end

  test "Threads marks the most recently started final when no games are live" do
    upcoming = create_game("Upcoming", start: 1.day.from_now)
    old = create_game("Old final", start: 3.days.ago, completed: true)
    recent = create_game("Recent final", start: 1.day.ago, status: "completed")
    create_game("Unscheduled final", completed: true)
    sign_in_as users(:one)

    get threads_path

    assert_select "[aria-label='Season games'] > a" do |cards|
      assert_equal [ old, recent, upcoming ].map { |game| game_path(game) }, cards.first(3).map { |card| card["href"] }
      assert_equal [ game_path(recent) ], cards.select { |card| card["data-featured"] == "true" }.map { |card| card["href"] }
      assert_includes cards.map { |card| card["href"] }, game_path(old)
    end
  end

  test "Threads leaves upcoming-only slate without an initial selection" do
    create_game("Upcoming", start: 1.day.from_now)
    create_game("TBD")
    sign_in_as users(:one)

    get threads_path

    assert_select "[aria-label='Season games'] > a", count: 2
    assert_select "[data-featured=true]", count: 0
  end

  test "past kickoffs without in-progress status are not live or featured" do
    final = create_game("Final", start: 3.hours.ago, status: "completed")
    unknown = create_game("Unknown", start: 2.hours.ago)
    scheduled = create_game("Scheduled", start: 1.hour.ago, status: "scheduled")
    sign_in_as users(:one)

    get threads_path

    [ unknown, scheduled ].each do |game|
      assert_select "a#threads_game_#{game.id}[data-game-status=upcoming].bg-white", count: 1
    end
    assert_select "[data-featured=true]#threads_game_#{final.id}", count: 1
  end

  test "Threads subscribes to game updates separately from general comments" do
    game = create_game("Live bowl", start: 1.hour.ago, status: "in_progress")
    sign_in_as users(:one)

    get threads_path

    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", count: 3 do |sources|
      assert_equal [ CommentMention.notification_stream_for(users(:one)).join(":"), "threads_games", "threads_comments" ],
                   sources.map { |source| Turbo.signed_stream_verifier.verified(source["signed-stream-name"]) }
    end
    assert_select "[aria-label='Season games'] > a#threads_game_#{game.id}[data-game-status=live][href=?]", game_path(game)
  end

  test "Threads game strip offers progressive carousel controls without replacing its scrollable region" do
    create_game("First bowl")
    create_game("Second bowl")
    sign_in_as users(:one)

    get threads_path

    assert_select "section[data-controller='threads-featured'][aria-labelledby='threads-games-heading']" do
      assert_select "h2#threads-games-heading", count: 0
      assert_select "div.overflow-x-clip > div[data-carousel-target='track'][role='region'][aria-label='Season games'][tabindex='0'].overflow-x-auto.threads-games-track.px-12.scroll-px-12 > a", count: 2
      assert_select "div.overflow-x-clip > div[aria-hidden='true'].pointer-events-none.absolute.inset-y-0.left-0.w-12.bg-linear-to-r.from-amber-50.to-transparent.dark\\:from-neutral-900", count: 1
      assert_select "div.overflow-x-clip > div[aria-hidden='true'].pointer-events-none.absolute.inset-y-0.right-0.w-12.bg-linear-to-l.from-amber-50.to-transparent.dark\\:from-neutral-900", count: 1
      assert_select "button.hidden[aria-label='Previous game'][data-carousel-target='previous'][data-action='carousel#previous']", 1
      assert_select "button.hidden[aria-label='Next game'][data-carousel-target='next'][data-action='carousel#next']", 1
    end
    styles = Rails.root.join("app/assets/stylesheets/application.css").read
    refute_match(/\.threads-games-track\b/, styles)
  end

  private

  def create_game(notes, **attributes)
    Game.create!({ cfbd_id: Game.maximum(:cfbd_id).to_i + 1, notes: notes, season: Current.season }.merge(attributes))
  end
end
