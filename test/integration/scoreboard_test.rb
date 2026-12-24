require "test_helper"

class ScoreboardTest < ActionDispatch::IntegrationTest
  test "scoreboard remains at the root URL" do
    assert_equal "/", root_path

    get "/"

    assert_response :success
    assert_select "h2#scoreboard-heading", text: "Scoreboard"
  end

  test "scoreboard keeps kickoff chronology while featuring the earliest live game" do
    now = Time.current
    later_live = scoreboard_game("Later live", start: now - 1.hour, status: "in_progress", period: "3", clock: "08:40")
    earliest_live = scoreboard_game("Earliest live", start: now - 3.hours, status: "in_progress", period: "2", clock: "04:12")
    upcoming = scoreboard_game("Upcoming", start: now + 1.day)
    final = scoreboard_game("Final", start: now - 1.day, completed: true)
    older_final = scoreboard_game("Older final", start: now - 2.days, completed: true)
    recent_final = scoreboard_game("Recent final", start: now - 2.hours, status: "completed")
    scoreboard_game("Other season", start: now - 4.hours, season: Current.season - 1)
    sign_in_as users(:one)

    get root_path

    assert_response :success
    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", 2 do |sources|
      assert_equal [ CommentMention.notification_stream_for(users(:one)).join(":"), "scoreboard_games" ],
        sources.map { |source| Turbo.signed_stream_verifier.verified(source["signed-stream-name"]) }
    end
    assert_select "[data-controller=scoreboard] [data-carousel-target=track] > [data-scoreboard-target=slide]" do |slides|
      assert_equal [ older_final, final, earliest_live, recent_final, later_live, upcoming ].map { |game| "game_#{game.id}" },
                   slides.map { |slide| slide.at_css("a")["id"] }
      assert_equal [ "game_#{earliest_live.id}" ], slides.select { |slide| slide["data-featured"] == "true" }.map { |slide| slide.at_css("a")["id"] }
      assert slides.all? { |slide| slide["class"].split.include?("self-center") }
      assert slides.all? { |slide| (slide["class"].split & %w[ring-2 ring-pine-700 ring-offset-2 dark:ring-pine-400 dark:ring-offset-neutral-900]).empty? }
    end
    assert_select "#game_#{earliest_live.id} [data-game-status]", text: "2nd Quarter · 04:12"
    assert_select "#game_#{later_live.id} [data-game-status]", text: "3rd Quarter · 08:40"
    assert_select "#game_#{final.id} [data-game-status]", text: "Final"
    assert_select "#game_#{earliest_live.id} span", text: "VS", count: 1
    assert_select "#game_#{final.id} span", text: "VS", count: 1
    assert_select "#game_#{earliest_live.id} table", count: 0
    assert_select "#game_#{final.id} table", count: 0
    assert_select "#game_#{earliest_live.id}.block.min-h-48.px-4.pt-4.pb-3:not(.h-full)"
    assert_select "[data-scoreboard-target=slide] [data-games-filter-target]", count: 0
    assert_select "[data-scoreboard-target=slide] span", text: "VS", count: 6
    { earliest_live => "live", later_live => "live", upcoming => "upcoming", final => "final", older_final => "final", recent_final => "final" }.each do |game, status|
      assert_select "#game_#{game.id}[data-scoreboard-status=?][data-scoreboard-kickoff=?]", status, game.start.iso8601
    end
    assert_select "[data-scoreboard-target=context][data-scoreboard-context]", text: /Live now/
    assert_select "button[aria-label='Previous game'][data-carousel-target='previous'][data-action='carousel#previous']", 1
    assert_select "button[aria-label='Next game'][data-carousel-target='next'][data-action='carousel#next']", 1
    assert_select "button[data-carousel-target='previous'].absolute.top-1\\/2, button[data-carousel-target='next'].absolute.top-1\\/2", count: 2
    assert_select "[aria-hidden=true].pointer-events-none.absolute", count: 2
    assert_select "[data-carousel-target=track][tabindex=0][aria-label='Games scoreboard'].overflow-x-auto.py-2", 1
    assert_select "[data-carousel-target=track].snap-x", count: 0
    assert_select "[data-carousel-target=track].snap-mandatory", count: 0
    assert_select "[data-scoreboard-target=slide].snap-start", count: 0
    assert_select "a[href=?]", my_picks_path, text: /My Picks/
    assert_select "section[aria-labelledby='scoreboard-heading'] a[href=?]", games_path, text: "All games →", count: 1
    assert_select "a[href=?]", leaders_path, text: /Leaders/
  end

  test "scoreboard clips outer overflow while keeping its track scrollable" do
    scoreboard_game("First", start: 1.day.from_now)
    scoreboard_game("Second", start: 2.days.from_now)

    get root_path

    assert_select "div.relative.mt-5.overflow-x-clip > [data-carousel-target=track].flex.overflow-x-auto", count: 1
    assert_select "[data-carousel-target=track] > [data-scoreboard-target=slide]", count: 2
    assert_select "div.relative.mt-5 > button[data-carousel-target]", count: 2
  end

  test "scoreboard labels live overtime and provider period text" do
    overtime = scoreboard_game("Overtime live", start: 1.hour.ago, status: "in_progress", period: "6", clock: "02:00")
    half = scoreboard_game("Halftime live", start: 2.hours.ago, status: "in_progress", period: "Half", clock: "00:00")

    get root_path

    assert_select "#game_#{overtime.id} [data-game-status]", text: "2OT · 02:00"
    assert_select "#game_#{half.id} [data-game-status]", text: "Halftime"
    card = Nokogiri::HTML.fragment(ApplicationController.render(partial: "games/game_card", locals: { game: overtime }))
    assert_equal "Live · 2OT · 02:00", card.at_css("[data-game-status]").text
    half_card = Nokogiri::HTML.fragment(ApplicationController.render(partial: "games/game_card", locals: { game: half }))
    assert_equal "Live · Halftime", half_card.at_css("[data-game-status]").text
  end

  test "scoreboard labels a live game without period or clock" do
    game = scoreboard_game("Live without details", start: 1.hour.ago, status: "in_progress")

    get root_path

    assert_select "#game_#{game.id}[data-scoreboard-status=live] [data-game-status]", text: "Live"
  end

  test "scoreboard and game cards label the end of the second quarter halftime" do
    game = scoreboard_game("Halftime", start: 1.hour.ago, status: "in_progress", period: "2", clock: "00:00")

    get root_path

    assert_select "#game_#{game.id} [data-game-status]", text: "Halftime"
    card = Nokogiri::HTML.fragment(ApplicationController.render(partial: "games/game_card", locals: { game: game }))
    assert_equal "Live · Halftime", card.at_css("[data-game-status]").text
  end

  test "scoreboard focuses latest finished game when no games are live" do
    scoreboard_game("Next up", start: 1.day.from_now)
    scoreboard_game("Later", start: 2.days.from_now)
    unknown = scoreboard_game("TBD")
    finished = scoreboard_game("Finished", start: 1.day.ago, status: "completed")
    recent = scoreboard_game("Recent finished", start: 1.hour.ago, completed: true)
    sign_in_as users(:one)

    get root_path

    assert_select "[data-scoreboard-target=slide] a" do |cards|
      assert_equal [ "Finished", "Recent finished", "Next up", "Later", "TBD" ], cards.map { |card| card.at_css("h3").text }
    end
    assert_select "[data-featured=true] > #game_#{recent.id}", count: 1
    assert_select "#game_#{unknown.id}[data-scoreboard-status=upcoming]:not([data-scoreboard-kickoff])"
    assert_select "#game_#{finished.id}[data-scoreboard-status=final]"
    assert_select "[data-scoreboard-context]", text: /Latest results/
  end

  test "scoreboard leaves upcoming-only slate without a featured game" do
    scoreboard_game("Future", start: 1.day.from_now)
    scoreboard_game("TBD")

    get root_path

    assert_select "[data-scoreboard-target=slide]", count: 2
    assert_select "[data-featured=true]", count: 0
  end

  test "past kickoff without an in-progress status stays upcoming and does not outrank a final" do
    final = scoreboard_game("Final", start: 3.hours.ago, status: "completed")
    [ nil, "scheduled" ].each do |status|
      game = scoreboard_game("Unconfirmed", start: 1.hour.ago, status: status, period: "2", clock: "04:12")
      get root_path

      assert_select "#game_#{game.id}[data-scoreboard-status=upcoming] time[data-game-status]", count: 1
      assert_select "[data-featured=true] > #game_#{final.id}", count: 1
      assert_select "[data-scoreboard-context]", text: "Latest results"
    end
  end

  test "scoreboard truncates long bowl names while retaining the full title" do
    name = "A Very Long Bowl Name That Would Otherwise Wrap Across Multiple Lines"
    game = scoreboard_game(name, start: 1.day.from_now)
    sign_in_as users(:one)

    get root_path

    assert_select "#game_#{game.id} h3.truncate[title=?]", name, text: name
  end

  test "scoreboard truncates long team names without widening the slide" do
    name = "A Very Long School Name That Would Overflow A Narrow Scoreboard Card"
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: name)
    game = scoreboard_game("Long matchup", away: away)

    get root_path

    assert_select "[data-scoreboard-target=slide].shrink-0 > #game_#{game.id}.min-w-0" do
      assert_select "div.mt-5.min-w-0 > div.min-w-0.flex-1 span.w-full.min-w-0.truncate[title=?]", name, text: name
    end
  end

  test "scoreboard puts unscheduled games last and breaks equal kickoffs by id" do
    kickoff = 1.day.from_now
    first = scoreboard_game("First", start: kickoff)
    second = scoreboard_game("Second", start: kickoff)
    unknown = scoreboard_game("Unknown")
    sign_in_as users(:one)

    get root_path

    assert_select "[data-scoreboard-target=slide] a" do |cards|
      assert_equal [ first, second, unknown ].map { |game| "game_#{game.id}" }, cards.map { |card| card["id"] }
    end
  end

  test "scoreboard focuses newest final when only completed games remain" do
    scoreboard_game("Older final", start: 2.days.ago, completed: true)
    scoreboard_game("Newest final", start: 1.day.ago, completed: true)
    scoreboard_game("Unknown final", completed: true)
    sign_in_as users(:one)

    get root_path

    assert_select "[data-scoreboard-target=slide] a" do |cards|
      assert_equal [ "Older final", "Newest final", "Unknown final" ], cards.map { |card| card.at_css("h3").text }
    end
    assert_select "[data-featured=true] a", text: /Newest final/, count: 1
  end

  test "replacement card changes scoreboard metadata from live to final" do
    game = scoreboard_game("Finishing game", start: 2.hours.ago, status: "in_progress")
    sign_in_as users(:one)
    get root_path

    assert_select "#game_#{game.id}[data-scoreboard-status=live]"
    game.update!(completed: true)
    card = Nokogiri::HTML.fragment(ApplicationController.render(partial: "scoreboard/scoreboard_game", locals: { game: game })).at_css("a")

    assert_equal "game_#{game.id}", card["id"]
    assert_equal "final", card["data-scoreboard-status"]
    assert_equal game.start.iso8601, card["data-scoreboard-kickoff"]
    assert_equal "Final", card.at_css("[data-game-status]").text
  end

  test "scoreboard renders overtime periods and totals without duplicate scores" do
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away", abbreviation: "AWY")
    home = Team.create!(cfbd_id: away.cfbd_id + 1, school: "Home", abbreviation: "HME")
    game = scoreboard_game("Overtime Bowl", away: away, home: home, completed: true,
                          away_line_scores: [ 7, 0, 3, 10, 3, 2 ], home_line_scores: [ 0, 7, 7, 3, 6 ],
                          away_points: 25, home_points: 23, start: 1.day.ago)
    sign_in_as users(:one)

    get root_path

    assert_select "#game_#{game.id}" do
      assert_select "h3", text: "Overtime Bowl"
      assert_select "div.mt-5.flex", count: 0
      assert_select "span", text: "VS", count: 0
      assert_select "img", count: 0
      assert_select "div.mt-5.min-w-0.max-w-full > div.min-w-0.overflow-x-auto > table[aria-label='Box score']", count: 1
      assert_select "table[aria-label='Box score']" do
        assert_select "thead th", text: "OT"
        assert_select "thead th", text: "2OT"
        assert_select "tbody tr:first-child", text: /AWY\s*7\s*0\s*3\s*10\s*3\s*2\s*25/
        assert_select "tbody tr:last-child", text: /HME\s*0\s*7\s*7\s*3\s*6\s*–\s*23/
      end
      assert_select "[data-game-status]", text: "Final"
    end
  end

  test "scoreboard replaces team logos and names with the box score when scored" do
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away", abbreviation: "AWY",
                        logos: [ "https://example.com/logos-dark/away.png", "https://example.com/logos/away.png" ])
    home = Team.create!(cfbd_id: away.cfbd_id + 1, school: "Home", abbreviation: "HME",
                        logos: [ "https://example.com/logos/home.png", "https://example.com/logos-dark/home.png" ])
    game = scoreboard_game("Logo Bowl", away: away, home: home, away_points: 7, home_points: 10)
    sign_in_as users(:one)

    get root_path

    assert_select "#game_#{game.id}" do
      assert_select "div.mt-5.flex.items-center", count: 0
      assert_select "img", count: 0
      assert_select "span", text: "VS", count: 0
      assert_select "div.mt-5.max-w-full > div.overflow-x-auto > table[aria-label='Box score']" do
        assert_select "tbody th[scope=row]", text: "AWY"
        assert_select "tbody th[scope=row]", text: "HME"
      end
    end
  end

  test "scoreboard keeps names aligned when a team lacks a logo and scores are unavailable" do
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away School", logos: [])
    home = Team.create!(cfbd_id: away.cfbd_id + 1, school: "Home School",
                        logos: [ "https://example.com/logos/home.png" ])
    game = scoreboard_game("One Logo", away: away, home: home)
    sign_in_as users(:one)

    get root_path

    assert_select "#game_#{game.id} div.mt-5.flex.items-center" do
      assert_select "> div:first-child > span[aria-hidden=true].size-12", count: 1
      assert_select "> div:first-child > span.truncate[title='Away School']", text: "Away School"
      assert_select "> span.shrink-0", text: "VS"
      assert_select "> div:last-child > img[src='https://example.com/logos/home.png'][alt='']", count: 1
      assert_select "> div:last-child > span.truncate[title='Home School']", text: "Home School"
    end
    assert_select "#game_#{game.id} div.mt-5.min-w-0.max-w-full", count: 0
    assert_select "#game_#{game.id} table[aria-label='Box score']", count: 0
  end

  test "scoreboard shows totals only or VS with missing teams and line scores" do
    scored = scoreboard_game("Scores only", away_points: 0, home_points: 14)
    unknown = scoreboard_game("No scores")
    sign_in_as users(:one)

    get root_path

    assert_select "#game_#{scored.id} table[aria-label='Box score']" do
      assert_select "thead th[scope=col]", count: 6 do |headers|
        assert_equal %w[1 2 3 4 T], headers.drop(1).map(&:text)
      end
      assert_select "tbody tr td", text: "–", count: 8
      assert_select "tbody th[scope=row]", text: "TBD", count: 2
      assert_select "tbody tr:first-child td", text: "0"
      assert_select "tbody tr:last-child td", text: "14"
    end
    assert_select "#game_#{scored.id} div.mt-5.flex", count: 0
    assert_select "#game_#{scored.id} span", text: "VS", count: 0
    assert_select "#game_#{unknown.id} div.mt-5.flex span.truncate[title=TBD]", text: "TBD", count: 2
    assert_select "#game_#{unknown.id} div.mt-5.flex span[aria-hidden=true].size-12", count: 2
    assert_select "#game_#{unknown.id} img", count: 0
    assert_select "#game_#{unknown.id} span", text: "VS"
    assert_select "#game_#{unknown.id} [data-game-status]", text: "Kickoff TBD"
    assert_select "#game_#{scored.id} [data-game-status]", text: "Kickoff TBD"
  end

  test "scoreboard uses a box score for one-sided scores and line scores without totals" do
    upcoming = scoreboard_game("Partial upcoming", start: 1.day.from_now, away_points: 0)
    live = scoreboard_game("Partial live", start: 1.hour.ago, status: "in_progress", home_line_scores: [ 7, 3 ])

    get root_path

    assert_select "#game_#{upcoming.id}[data-scoreboard-status=upcoming]" do
      assert_select "table[aria-label='Box score']" do
        assert_select "thead th[scope=col]", count: 6 do |headers|
          assert_equal %w[1 2 3 4 T], headers.drop(1).map(&:text)
        end
        assert_select "tbody tr td", text: "–", count: 9
        assert_select "tbody tr:first-child td:last-child", text: "0"
        assert_select "tbody tr:last-child td:last-child", text: "–"
      end
      assert_select "div.mt-5.flex", count: 0
      assert_select "span", text: "VS", count: 0
    end
    assert_select "#game_#{live.id}[data-scoreboard-status=live]" do
      assert_select "table[aria-label='Box score']" do
        assert_select "thead th[scope=col]", count: 6 do |headers|
          assert_equal %w[1 2 3 4 T], headers.drop(1).map(&:text)
        end
        assert_select "tbody tr:first-child td", text: "–", count: 5
        assert_select "tbody tr:last-child td", text: "–", count: 3
        assert_select "tbody tr:last-child td:last-child", text: "–"
        assert_select "tbody tr:last-child", text: /7\s*3\s*–\s*–\s*–/
      end
      assert_select "div.mt-5.flex", count: 0
      assert_select "span", text: "VS", count: 0
    end
  end

  test "scoreboard has an empty state when the current season has no games" do
    scoreboard_game("Old Bowl", season: Current.season - 1)
    sign_in_as users(:one)

    get root_path

    assert_select "[data-carousel-target=track]", 0
    assert_select "[data-scoreboard-empty]", text: /No games yet/
    assert_select "[data-scoreboard-empty] a[href=?]", threads_path, text: "Join the conversation →", count: 1
    assert_select "[data-scoreboard-empty] a", text: "Browse games →", count: 0
    assert_select "section[aria-labelledby='scoreboard-heading'] a[href=?]", games_path, text: "All games →", count: 0
  end

  test "desktop navigation lists scoreboard before games and picks" do
    sign_in_as users(:one)

    get root_path

    assert_response :success
    assert_select "header nav[aria-label='Main navigation'] > a" do |links|
      assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
      assert_equal root_path, links.first["href"]
    end
  end

  test "next move links to Threads instead of Games" do
    get root_path

    assert_response :success
    assert_select "section[aria-labelledby='next-move-heading']" do
      assert_select "a[href=?]", threads_path, text: /Threads →.*Join the conversation around every game/
      assert_select "a", text: /Games →/, count: 0
    end
  end

  test "signed-in scoreboard does not embed general comments" do
    Comment.create!(user: users(:one), body: "General discussion")
    sign_in_as users(:one)

    get root_path

    assert_response :success
    assert_select "section[data-comments]", count: 0
    assert_select "main", text: /General discussion/, count: 0
    assert_select "header nav[aria-label='Main navigation'] a[href=?]", threads_path, text: "Threads"
    assert_select "nav[aria-label='Mobile navigation'] a[href=?]", threads_path, text: "Threads"
  end

  test "navbar stays sticky on mobile and fixed on desktop with room for content" do
    get root_path

    assert_response :success
    assert_select "body[class~='sm:pt-[var(--navbar-height,76px)]'] > header[data-controller='navbar-height'].sticky.top-0.z-30[class~='sm:fixed'][class~='sm:inset-x-0'][class~='sm:top-0'] + main", 1
  end

  test "authenticated user sees brand navigation and can sign out" do
    users(:one).update!(display_name: "Pat Example")
    sign_in_as users(:one)

    get root_path

    assert_response :success
    assert_select "section[aria-labelledby='scoreboard-heading'] h2#scoreboard-heading", text: "Scoreboard"
    assert_select "section[aria-labelledby='next-move-heading'] h2#next-move-heading", text: "Your next move"
    assert_select "body.bg-linear-to-b[class~='from-amber-50'][class~='to-[#f5efdf]'][class~='dark:from-neutral-900'][class~='dark:to-neutral-950']", 1
    assert_select "main.bg-linear-to-b", 0
    assert_select "body.dark\\:bg-neutral-950.dark\\:text-neutral-100"
    assert_select "h2#scoreboard-heading.dark\\:text-neutral-100", text: "Scoreboard"
    assert_select "header.sticky.top-0.z-30.bg-black.text-white[class~='sm:fixed'][class~='sm:inset-x-0'][class~='sm:top-0'][class~='sm:bg-linear-to-b'][class~='sm:from-neutral-800'][class~='sm:to-black']:not(.bg-linear-to-b):not(.from-neutral-800):not(.to-black):not(.shadow-md):not([class~='shadow-black/25'])", 1
    assert_select "header.border-b", 0
    assert_select "details > div.bg-black:not(.border):not(.border-neutral-800):not(.bg-linear-to-b):not(.from-neutral-900):not(.to-black):not(.shadow-lg)"
    assert_select "header div.text-neutral-100 > svg[data-icon=mouthguard][aria-hidden=true] + span", text: "Mouthguard", count: 1
    assert_select "header div.text-neutral-100 > svg.size-8.text-amber-500[viewBox='0 0 24 24'][fill=currentColor] path[d='M2 5a2 2 0 0 1 4 0v4a6 6 0 0 0 12 0V5a2 2 0 0 1 4 0v4A10 10 0 0 1 2 9V5Z']", count: 1
    assert_select "h2#next-move-heading.dark\\:text-neutral-100", text: "Your next move"
    assert_select "head script[src*='theme']", 1
    assert_select "header [data-theme-toggle][type=button][role=switch][aria-label='Dark Mode'][title='Toggle dark mode'][aria-checked=false]", 1
    assert_select "header [data-theme-toggle].size-11:not(.w-full):not(.bg-pine-400)[class*='hover:'][class*='focus-visible:']", 1
    assert_select "header [data-theme-toggle] > span", 0
    assert_select "header [data-theme-toggle] > svg[data-theme-icon=off].text-pine-400[aria-hidden=true]:not([hidden]) path[d='M12 3c.132 0 .263 0 .393 0a7.5 7.5 0 0 0 7.92 12.446a9 9 0 1 1 -8.313 -12.454l0 .008']", 1
    assert_select "header [data-theme-toggle] > svg[data-theme-icon=on].text-pine-400[aria-hidden=true][hidden] path[d='M8 12a4 4 0 1 0 8 0a4 4 0 1 0 -8 0']", 1
    assert_select "header > div.flex-wrap > div.items-center.gap-2" do
      assert_select "> [data-theme-toggle]", 1
      assert_select "> div.sm\\:flex > details > summary", 1
      assert_select "> details.sm\\:hidden > summary", 1
    end
    assert_select "header [data-theme-system]", 0
    assert_select "header a", text: "Mouthguard", count: 0
    assert_select "header nav[aria-label='Main navigation']", 1
    assert_select "header nav[aria-label='Main navigation'] > a[href=?]", root_path, text: "Scoreboard", count: 1
    assert_select "details.hidden.sm\\:block[data-close-on-outside]", 1 do
      assert_select "summary.h-11.w-40.border.border-transparent.text-neutral-100[class~='hover:border-pine-500'][class~='hover:bg-neutral-800']:not(.bg-pine-900):not(.bg-pine-950):not([class~='border-pine-900'])[class*='focus-visible:']", text: /Pat Example/
      assert_select "summary > span.min-w-0.flex-1.truncate[title='Pat Example']", text: "Pat Example"
      assert_select "summary > svg:first-child.size-6.shrink-0[aria-hidden=true] path[d='M6.168 18.849a4 4 0 0 1 3.832 -2.849h4a4 4 0 0 1 3.834 2.855']", count: 1
      assert_select "summary > img", count: 0
      assert_select "summary svg[aria-hidden='true'] path[d='M6 9l6 6l6 -6']"
      assert_select "[data-theme-toggle]", 0
      assert_select "div.absolute.w-56 > form > button.w-full.min-h-11.px-3", text: "Sign Out"
      assert_select "form[action=?][method=post]", session_path do
        assert_select "button", text: "Sign Out"
        assert_select "input[type=hidden][name=_method][value=delete]"
      end
    end
    assert_select "details.sm\\:hidden:not(.relative)[data-close-on-outside]", 1 do
      assert_select "summary.size-11:not(.w-48)[class*='focus-visible:']" do
        assert_select "svg[viewBox='0 0 24 24'] path[d='M4 6l16 0']"
        assert_select "span.sr-only", text: "Open navigation menu"
      end
      assert_select "div.absolute.inset-x-0.top-full.w-full.z-20:not(.mt-2):not(.w-56)" do
        assert_select "div.mx-auto.max-w-6xl.px-5" do
          assert_select "nav[aria-label='Mobile navigation']", 1
          assert_select "nav[aria-label='Mobile navigation'] > a[href=?]", root_path, text: "Scoreboard", count: 1
          assert_select "[data-theme-toggle]", 0
          assert_select "form[action=?][method=post]", session_path do
            assert_select "button", text: "Sign Out"
            assert_select "input[type=hidden][name=_method][value=delete]"
          end
        end
      end
    end

    delete session_path

    assert_redirected_to new_session_path

    get root_path

    assert_response :success
    assert_select "header nav[aria-label='Main navigation'] a[href=?]", games_path, text: "Games"
    assert_select "header details.hidden.sm\\:block", count: 0
    assert_select "header details.sm\\:hidden", count: 1
    assert_select "header a[href=?]", new_session_path, text: "Sign In", count: 2
  end

  test "desktop account summary displays an attached avatar before the name" do
    user = users(:one)
    user.avatar.attach(fixture_file_upload("avatar.svg", "image/svg+xml"))
    sign_in_as user

    get root_path

    assert_response :success
    assert_select "details.hidden.sm\\:block > summary" do
      assert_select "img:first-child.size-6.shrink-0.rounded-full.object-cover[alt=''][src*='/rails/active_storage/blobs/']", count: 1
      assert_select "svg.size-6", count: 0
      assert_select "span.truncate", text: "Player"
    end
    assert_select "details.sm\\:hidden > summary svg path[d='M4 6l16 0']", count: 1
  end

  test "signed-in mobile menu retains account actions below public navigation" do
    users(:one).update!(display_name: "Pat Example")
    sign_in_as users(:one)

    get root_path

    assert_response :success
    assert_select "details.sm\\:hidden" do
      assert_select "nav[aria-label='Mobile navigation'] > a" do |links|
        assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
      assert_select "nav + br + hr + br + div.flex.items-center", text: /Pat Example/
      assert_select "a[href=?]", profile_path, text: "My Profile"
      assert_select "a[href=?]", my_picks_path, text: "My Picks"
      assert_select "form[action=?] button", session_path, text: "Sign Out"
      assert_select "form[action=?] button.min-h-11.w-full.px-3.text-left.font-medium:not(.text-sm)", session_path, text: "Sign Out"
      assert_select "a[href=?]", new_session_path, count: 0
    end
    assert_select "details.hidden.sm\\:block > summary", text: /Pat Example/
    assert_select "header a[href=?]", new_session_path, count: 0
  end

  test "account menu uses full name or Player when display name is absent" do
    user = users(:two)
    user.update!(display_name: nil, first_name: "Sam", last_name: "Example")
    sign_in_as user

    get root_path
    assert_select "details.hidden.sm\\:block > summary", text: /Sam Example/

    user.update!(display_name: nil, first_name: "Player", last_name: "Account")
    get root_path
    assert_select "details.hidden.sm\\:block > summary", text: /Player Account/
  end

  test "long account names stay within the account menus" do
    user = users(:one)
    name = ("Very long account name " * 12).strip
    user.update!(display_name: name)
    sign_in_as user

    get root_path

    assert_select "header > div.flex-wrap > div.items-center.gap-2 > div.sm\\:flex.min-w-0.max-w-full" do
      assert_select "details.min-w-0.max-w-full > summary.h-11.w-40" do
        assert_select "span.min-w-0.flex-1.truncate[title=?]", name, text: name
      end
      assert_select "details > div.absolute.right-0.w-56[class~='max-w-[calc(100vw-2.5rem)]']"
    end
    assert_select "details.sm\\:hidden > div > div > div.flex.items-center.gap-2" do
      assert_select "> svg.size-6.shrink-0[aria-hidden=true]", count: 1
      assert_select "> span.min-w-0.flex-1.truncate[title=?]", name, text: name
    end
  end

  test "anonymous visitor sees the public scoreboard and shared navigation" do
    game = scoreboard_game("Visitor Bowl", start: 1.day.from_now)

    get root_path

    assert_response :success
    assert_select "h2#scoreboard-heading", text: "Scoreboard"
    assert_select "head link[rel=stylesheet][href*='lexxy']", count: 1
    assert_select "#game_#{game.id} h3", text: "Visitor Bowl"
    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", 1 do |sources|
      assert_equal "scoreboard_games", Turbo.signed_stream_verifier.verified(sources.first["signed-stream-name"])
    end
    assert_select "header div.text-neutral-100 > svg[data-icon=mouthguard][aria-hidden=true] + span", text: "Mouthguard", count: 1
    assert_select "header nav[aria-label='Main navigation'] > a" do |links|
      assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
      assert_equal root_path, links.first["href"]
    end
    assert_select "header [data-theme-toggle]", count: 1
    assert_select "header > div.flex-wrap > div.items-center.gap-2 > div.sm\\:flex a.h-11.w-40[href=?]", new_session_path, text: "Sign In", count: 1
    assert_select "header details.hidden.sm\\:block", count: 0
    assert_select "header details.sm\\:hidden", count: 1 do
      assert_select "summary span.sr-only", text: "Open navigation menu"
      assert_select "nav[aria-label='Mobile navigation'] > a" do |links|
        assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
      assert_select "nav + br + hr + br + a[href=?]", new_session_path, text: "Sign In", count: 1
      assert_select "a[href=?]", profile_path, count: 0
      assert_select "a[href=?]", my_picks_path, count: 0
      assert_select "form[action=?]", session_path, count: 0
    end
  end

  test "cable session marker changes across sign in and sign out" do
    get root_path
    assert_select "body[data-cable-session='']"

    post session_path, params: { email_address: users(:one).email_address, password: "password" }
    assert_response :redirect
    get root_path
    assert_select "body[data-cable-session=?]", users(:one).sessions.last.id.to_s

    delete session_path
    assert_response :redirect
    get root_path
    assert_select "body[data-cable-session='']"
  end

  test "mouthguard asset leaves size and color to the view" do
    assert_not File.exist?(Rails.root.join("app/assets/svg/icons/tabler/filled/mouthguard.svg"))
    asset = Nokogiri::XML(File.read(Rails.root.join("app/assets/svg/icons/custom/mouthguard.svg"))) { |config| config.strict }
    svg = asset.root

    assert_equal "0 0 24 24", svg["viewBox"]
    assert_equal "currentColor", svg["fill"]
    assert_nil svg["width"]
    assert_nil svg["height"]
    assert_nil svg["class"]
    assert_equal "M2 5a2 2 0 0 1 4 0v4a6 6 0 0 0 12 0V5a2 2 0 0 1 4 0v4A10 10 0 0 1 2 9V5Z", svg.at_xpath("./*[local-name()='path']")["d"]
    refute_match(/#[0-9a-fA-F]{3,8}\b|\b(?:white|black|amber)\b/, asset.to_xml)
  end

  test "anonymous sign in and password forms offer theme controls and dark inputs" do
    get new_session_path

    assert_response :success
    assert_select "body.bg-linear-to-b[class~='from-amber-50'][class~='to-[#f5efdf]'][class~='dark:from-neutral-900'][class~='dark:to-neutral-950']", 1
    assert_select "main.bg-linear-to-b", 0
    assert_select "header [data-theme-toggle][type=button][role=switch][aria-label='Dark Mode'][title='Toggle dark mode'][aria-checked=false]", 1
    assert_select "header [data-theme-system]", 0
    assert_select "body.bg-amber-50.dark\\:bg-neutral-950"
    assert_select "header.bg-black.text-white[class~='sm:bg-linear-to-b'][class~='sm:from-neutral-800'][class~='sm:to-black']:not(.bg-linear-to-b):not(.from-neutral-800):not(.to-black):not(.shadow-md):not([class~='shadow-black/25'])"
    assert_select "header.border-b", 0
    assert_select "header div.text-neutral-100 > svg[data-icon=mouthguard] + span", text: "Mouthguard"
    assert_select "header div.flex-wrap > div.items-center.gap-2" do
      assert_select "> [data-theme-toggle].size-11[class*='focus-visible:'][role=switch]", 1
      assert_select "[data-theme-icon=off][aria-hidden=true]:not([hidden]) path[d='M12 3c.132 0 .263 0 .393 0a7.5 7.5 0 0 0 7.92 12.446a9 9 0 1 1 -8.313 -12.454l0 .008']", 1
      assert_select "[data-theme-icon=on][aria-hidden=true][hidden] path[d='M8 12a4 4 0 1 0 8 0a4 4 0 1 0 -8 0']", 1
      assert_select "div.sm\\:flex a[href=?]", new_session_path, text: "Sign In"
    end
    assert_select "header [data-theme-toggle].bg-pine-400", 0
    assert_select "input[name='email_address'].dark\\:bg-neutral-800.dark\\:border-neutral-400.dark\\:text-neutral-100.dark\\:placeholder\\:text-neutral-400", 1
    assert_select "input[name='email_address'].border-pine-950.focus\\:outline-pine-950.dark\\:focus\\:outline-pine-400", 1
    assert_select "input[name='password'].dark\\:bg-neutral-800.dark\\:border-neutral-400.dark\\:text-neutral-100.dark\\:placeholder\\:text-neutral-400", 1
    assert_select "input[type=submit].bg-pine-900.dark\\:bg-pine-700.dark\\:text-neutral-100:not(.bg-linear-to-b):not(.shadow-sm)", 1

    get new_password_path
    assert_select "header.bg-black"
    assert_select "header [data-theme-toggle]", 1
    assert_select "input[name='email_address'].dark\\:bg-neutral-800.dark\\:border-neutral-400.dark\\:text-neutral-100.dark\\:placeholder\\:text-neutral-400", 1
    assert_select "input[type=submit].bg-pine-900.dark\\:bg-pine-700.dark\\:text-neutral-100:not(.bg-linear-to-b):not(.shadow-sm)", 1

    get edit_password_path(users(:one).password_reset_token)
    assert_select "header.bg-black"
    assert_select "header [data-theme-toggle]", 1
    assert_select "input[name='password'].dark\\:bg-neutral-800.dark\\:border-neutral-400.dark\\:text-neutral-100.dark\\:placeholder\\:text-neutral-400", 1
    assert_select "input[name='password_confirmation'].dark\\:bg-neutral-800.dark\\:border-neutral-400.dark\\:text-neutral-100.dark\\:placeholder\\:text-neutral-400", 1
    assert_select "input[type=submit].bg-pine-900.dark\\:bg-pine-700.dark\\:text-neutral-100:not(.bg-linear-to-b):not(.shadow-sm)", 1
  end

  private

  def scoreboard_game(notes, **attributes)
    Game.create!({ cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, notes: notes }.merge(attributes))
  end
end
