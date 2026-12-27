require "test_helper"

class GameShowTest < ActionDispatch::IntegrationTest
  test "hero filters ERADM and displays TBD without another channel" do
    start = 1.day.from_now
    mixed = Game.create!(cfbd_id: 92_101, start: start, tv: "ESPN, ERADM")
    sole = Game.create!(cfbd_id: 92_102, start: start, tv: "eradm")
    sign_in_as users(:one)

    get game_path(mixed)
    assert_select "#game_hero_#{mixed.id} [data-broadcast]", text: "ESPN", count: 1
    assert_select "#game_hero_#{mixed.id} [data-matchup-header] > p > time[data-kickoff][datetime=?] + span + [data-broadcast]", start.iso8601

    get game_path(sole)
    assert_select "#game_hero_#{sole.id} [data-broadcast]", text: "TBD", count: 1
    assert_select "#game_hero_#{sole.id} [data-matchup-header] > p > time[data-kickoff][datetime=?] + span + [data-broadcast]", start.iso8601
  end

  test "subscribes to the game stream and renders a replaceable hero" do
    game = Game.create!(cfbd_id: 92_013, start: 1.day.from_now)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", count: 3 do |sources|
      assert_equal [ CommentMention.notification_stream_for(users(:one)).join(":"), game.to_gid_param, "game_comments_#{game.id}" ],
                   sources.map { |source| Turbo.signed_stream_verifier.verified(source["signed-stream-name"]) }
    end
    assert_select "[data-picks-layout] > [data-game-content][class~='min-w-0']:first-child" do
      assert_select "> section#game_hero_#{game.id}[aria-labelledby='matchup-title']:first-child + section[data-comments]", count: 1
    end
    assert_select "[data-picks-layout] > section[data-comments]", count: 0
  end

  test "future game hides picks and picker identities in desktop panels" do
    away = Team.create!(cfbd_id: 92_001, school: "Secret Away")
    home = Team.create!(cfbd_id: 92_002, school: "Secret Home")
    game = Game.create!(cfbd_id: 92_003, away: away, home: home, start: 1.day.from_now)
    users(:one).update!(display_name: "Hidden Picker")
    Pick.create!(game: game, user: users(:one), team: away)
    sign_in_as users(:two)

    get game_path(game)

    assert_response :success
    assert_select "[data-picks-side]", count: 0
    assert_select "[data-picks-layout][class~='max-w-3xl'][class~='mx-auto'][class~='w-full']", count: 1
    assert_select "[data-picks-layout][class*='lg:grid-cols-']", count: 0
    assert_select "main", text: /Hidden Picker|one@example.com/, count: 0
    assert_select "main", text: "Picks hidden until kickoff", count: 0
    assert_select "[data-mobile-picks]", count: 0
    assert_select "[data-matchup]", count: 1
  end

  test "locked game groups selected users by side in desktop panels" do
    away = Team.create!(cfbd_id: 92_006, school: "Away School")
    home = Team.create!(cfbd_id: 92_007, school: "Home School")
    game = Game.create!(cfbd_id: 92_008, away: away, home: home, start: 1.hour.ago)
    users(:one).update!(display_name: "Away Fan")
    users(:two).update!(display_name: "Home Fan")
    Pick.create!(game: game, user: users(:one), team: away)
    Pick.create!(game: game, user: users(:two), team: home)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "[data-picks-layout][class*='grid-cols-1'][class*='lg:grid-cols-']" do
      assert_select "> [data-picks-side='away'][aria-label='Away picks'][class~='hidden'][class~='lg:block']:first-child", count: 1
      assert_select "> [data-game-content]:nth-child(2)" do
        assert_select "> section[aria-labelledby='matchup-title'][class*='rounded-2xl'][class*='border'][class*='bg-white']:first-child" do
          assert_select "> [data-matchup-header]:first-child + [data-matchup-content]", count: 1
          assert_select "> [data-matchup-header] > #matchup-title", count: 1
          assert_select "> [data-matchup-header] > p > [data-kickoff]", count: 1
          assert_select "> [data-matchup-content] [data-matchup]", count: 1
        end
        assert_select "> section[data-comments]:last-child", count: 1
        assert_select "[data-picks-side]", count: 0
      end
      assert_select "> [data-picks-side='home'][aria-label='Home picks'][class~='hidden'][class~='lg:block']:last-child", count: 1
      assert_select "[data-mobile-picks]", count: 0
    end
    assert_select "[data-picks-side] h2", count: 0
    assert_select "[data-picks-side='away'] ul li", text: "Away Fan", count: 1
    assert_select "[data-picks-side='home'] ul li", text: "Home Fan", count: 1
    assert_select "[data-picks-side] ul li[class~='bg-sky-300'][class~='text-sky-950'][class~='dark:bg-amber-200'][class~='dark:text-amber-950'][class~='shadow-md'][class~='dark:shadow-black/30']", count: 2
    assert_select "[data-picks-side] ul li[class~='aspect-square'][class~='w-full'][class~='max-w-32'][class~='mx-auto']", count: 2
    assert_select "[data-picks-side] ul li[class~='flex'][class~='items-center'][class~='justify-center']", count: 2
    assert_select "[data-picks-side] ul li[class~='-rotate-1'][class~='odd:rotate-1'][class~='text-center'][class~='text-lg']", count: 2
    assert_select "[data-picks-side] ul li[class~=\"font-['Permanent_Marker']\"]", count: 2
    assert_select "[data-picks-side] ul li[style]", count: 0
    assert_select "[data-picks-side='away']", text: /Home Fan/, count: 0
    assert_select "[data-picks-side='home']", text: /Away Fan/, count: 0
    assert_select "[data-picks-side] p", text: "Picks hidden until kickoff", count: 0
    assert_select "[data-mobile-picks]", count: 0
  end

  test "picker note font is referenced by the served stylesheet and available locally" do
    font_url = ActionController::Base.helpers.asset_path("permanent_marker/PermanentMarker-Regular.ttf")

    get ActionController::Base.helpers.asset_path("application.css")

    assert_response :success
    assert_includes response.body, "url(\"#{font_url}\")"
    assert_includes response.body, "font-display: swap"

    get font_url

    assert_response :success
    assert_equal "font/ttf", response.media_type
  end

  test "locked game without selections omits both side panels and centers content" do
    game = Game.create!(cfbd_id: 92_009, start: 1.hour.ago)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-picks-side]", count: 0
    assert_select "[data-picks-layout][class~='max-w-3xl'][class~='mx-auto'][class~='w-full']", count: 1
    assert_select "[data-picks-layout][class*='lg:grid-cols-']", count: 0
    assert_select "[data-picks-layout] > [data-game-content]:only-child", count: 1
    assert_select "[data-mobile-picks]", count: 0
  end

  test "locked game ignores unselected picks and omits the other side" do
    away = Team.create!(cfbd_id: 92_010, school: "Away School")
    home = Team.create!(cfbd_id: 92_011, school: "Home School")
    game = Game.create!(cfbd_id: 92_012, away: away, home: home, start: 1.hour.ago)
    users(:one).update!(display_name: "Away Fan")
    users(:two).update!(display_name: "No Selection Fan")
    Pick.create!(game: game, user: users(:one), team: away)
    Pick.create!(game: game, user: users(:two), team: nil)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-picks-side='away'] ul li", text: "Away Fan", count: 1
    assert_select "[data-picks-side='home']", count: 0
    assert_includes css_select("[data-picks-layout]").sole["class"], "lg:grid-cols-[minmax(0,1fr)_minmax(0,3fr)]"
    assert_select "[data-picks-side]", text: /No Selection Fan/, count: 0
    assert_select "[data-mobile-picks]", count: 0
  end

  test "locked game with only home picks renders home panel beside content" do
    home = Team.create!(cfbd_id: 92_014, school: "Home School")
    game = Game.create!(cfbd_id: 92_015, home: home, start: 1.hour.ago)
    users(:one).update!(display_name: "Home Fan")
    Pick.create!(game: game, user: users(:one), team: home)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-picks-side='away']", count: 0
    assert_select "[data-picks-layout] > [data-game-content]:first-child", count: 1
    assert_select "[data-picks-side='home'] ul li", text: "Home Fan", count: 1
    assert_includes css_select("[data-picks-layout]").sole["class"], "lg:grid-cols-[minmax(0,3fr)_minmax(0,1fr)]"
  end

  test "matchup shows bowl title, teams, box-score totals, kickoff and broadcast" do
    away = Team.create!(cfbd_id: 91_001, school: "Away School",
                        logos: [ "https://example.com/logos-dark/48/away.png", "https://example.com/logos/48/away.png" ])
    home = Team.create!(cfbd_id: 91_002, school: "Home School", logos: [ "https://example.com/logos/48/home.png" ])
    kickoff = 1.day.from_now
    game = Game.create!(cfbd_id: 91_003, notes: "Championship Bowl", away: away, home: home,
                        away_points: 0, home_points: 42, period: "1", clock: "14:00", start: kickoff, tv: "ESPN")
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "main h1", text: "Championship Bowl", count: 1
    assert_select "main h1", count: 1
    assert_equal 1, css_select("main").text.scan("Championship Bowl").length
    assert_select "#game_hero_#{game.id} [data-matchup-header][class~='py-4'][class~='sm:py-8'][class~='dark:border-pine-600'][class~='dark:bg-pine-800']"
    assert_select "#game_hero_#{game.id} [data-matchup-content] > div[class~='py-5'][class~='sm:py-12']" do
      assert_select "> div[class~='gap-1'][class~='sm:gap-6']"
      assert_select "[data-team][class~='gap-2'][class~='sm:gap-3']", count: 2
    end
    assert_select "[data-team] img[class~='size-12'][class~='sm:size-24']", count: 3
    assert_select "[data-team='away'] h2", text: "Away School"
    assert_select "[data-team='home'] h2", text: "Home School"
    assert_select "[data-team] [data-score]", count: 0
    assert_select "[data-matchup] table[aria-label='Box score']" do
      assert_select "thead th[aria-label='Total']", text: "T"
      assert_select "tbody tr:first-child td:last-child", text: "0"
      assert_select "tbody tr:last-child td:last-child", text: "42"
    end
    assert_select "img[src='https://example.com/logos/48/away.png'][alt='']", count: 1
    assert_select "img[src='https://example.com/logos-dark/48/away.png'][alt='']", count: 1
    assert_select "img[src='https://example.com/logos/48/home.png'][alt='']", count: 1
    assert_select "h1#matchup-title + p > time[data-kickoff][datetime=?][data-controller='local-time']", kickoff.iso8601
    assert_select "[data-matchup] [data-game-status]", count: 0
    assert_select "[data-matchup-header] > p", text: /#{Regexp.escape(kickoff.strftime("%b %-d, %Y at %-I:%M %p"))}\s*·\s*ESPN/
    assert_select "[data-matchup-header] > p > time[data-kickoff] + span[aria-hidden='true'] + [data-broadcast]", text: "ESPN", count: 1
    assert_select "[data-matchup-content] [data-broadcast]", count: 0
    assert_select "[data-matchup-content] div[class~='mt-5'][class~='border-t']", count: 0
    assert_select "[data-matchup] [data-broadcast]", count: 0
    assert_select "[data-kickoff]", count: 1
    assert_select "[data-game-status]", count: 0
    assert_select "[data-matchup]", text: /VS/, count: 0
  end

  test "pregame and missing matchup data have readable fallbacks" do
    game = Game.create!(cfbd_id: 91_004, start: 1.day.from_now)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "main h1", text: "Game", count: 1
    assert_select "main h1", count: 1
    assert_select "[data-team='away']", text: /TBD/
    assert_select "[data-team='home']", text: /TBD/
    assert_select "[data-team] div[aria-hidden='true'][class~='size-12'][class~='sm:size-24']", count: 2
    assert_select "[data-matchup] > span.text-2xl.font-black[class~='sm:text-4xl']", text: "VS"
    assert_select "[data-matchup].overflow-x-auto", count: 0
    assert_select "[data-matchup] .overflow-x-auto", count: 0
    assert_select "[data-matchup] table", count: 0
    assert_select "[data-matchup] [data-game-status]", count: 0
    assert_select "[data-score]", count: 0
    assert_select "[data-matchup-header] > p > time[data-kickoff][datetime=?][data-controller='local-time']", game.start.iso8601
    assert_select "[data-matchup-header] > p > time[data-kickoff] + span + [data-broadcast]", text: "TBD", count: 1
    assert_select "[data-matchup-content] [data-broadcast]", count: 0
    assert_select "img", count: 0
  end

  test "matchup displays four quarters and total points in a box score" do
    away = Team.create!(cfbd_id: 91_011, school: "Away School", abbreviation: "AWY")
    home = Team.create!(cfbd_id: 91_012, school: "Home School", abbreviation: "HME")
    game = Game.create!(cfbd_id: 91_013, away: away, home: home,
                        away_line_scores: [ 7, 0, 3, 10 ], home_line_scores: [ 0, 7, 7, 3 ],
                        start: 1.day.from_now, away_points: 20, home_points: 17)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "[data-matchup]:not(.overflow-x-auto) > div.overflow-x-auto > table[aria-label='Box score']", count: 1
    assert_select "[data-matchup] table[aria-label='Box score']" do
      assert_select "thead th[scope='col']", text: "1"
      assert_select "thead th[scope='col']", text: "2"
      assert_select "thead th[scope='col']", text: "3"
      assert_select "thead th[scope='col']", text: "4"
      assert_select "thead th[scope='col'][aria-label='Total']", text: "T"
      assert_select "tbody tr", count: 2
      assert_select "tbody tr:first-child", text: /AWY\s*7\s*0\s*3\s*10\s*20/
      assert_select "tbody tr:last-child", text: /HME\s*0\s*7\s*7\s*3\s*17/
      assert_select "tbody th[scope='row']", count: 2
    end
    assert_select "[data-team] [data-score]", count: 0
  end

  test "matchup labels overtime and leaves missing periods and points blank with a dash" do
    away = Team.create!(cfbd_id: 91_014, school: "Away School")
    game = Game.create!(cfbd_id: 91_015, away: away,
                        away_line_scores: [ 7, 7, 0, 7, 3, 2 ],
                        home_line_scores: [ 0, 0, 7, 14, 3 ], start: 1.day.from_now, away_points: 26)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "[data-matchup] table" do
      assert_select "thead th[scope='col']", text: "OT"
      assert_select "thead th[scope='col']", text: "2OT"
      assert_select "tbody tr:first-child", text: /Away School\s*7\s*7\s*0\s*7\s*3\s*2\s*26/
      assert_select "tbody tr:last-child", text: /TBD\s*0\s*0\s*7\s*14\s*3\s*–\s*–/
    end
    assert_select "[data-score]", count: 0
  end

  test "scores without line scores remain visible as box-score totals" do
    game = Game.create!(cfbd_id: 91_016, start: 1.day.from_now, away_points: 21, home_points: 17)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] table[aria-label='Box score']" do
      assert_select "thead th[scope='col']", count: 6 do |headers|
        assert_equal %w[1 2 3 4 T], headers.drop(1).map(&:text)
      end
      assert_select "tbody tr td", text: "–", count: 8
      assert_select "thead th[aria-label='Total']", text: "T"
      assert_select "tbody tr:first-child td:last-child", text: "21"
      assert_select "tbody tr:last-child td:last-child", text: "17"
    end
    assert_select "[data-team] [data-score]", count: 0
  end

  test "live games with partial scores keep VS with status beneath it" do
    game = Game.create!(cfbd_id: 91_005, start: 1.hour.ago, completed: false,
                        status: "in_progress", period: "2", clock: "08:34", away_points: 7)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] > span + [data-game-status]", text: "2nd Quarter · 08:34", count: 1
    assert_select "[data-matchup] > span", text: "VS", count: 1
    assert_select "[data-score]", count: 0
    assert_select "[data-matchup] table[aria-label='Box score']", count: 0
    assert_select "[data-matchup-header] > p > time[data-kickoff][datetime=?]", game.start.iso8601
    assert_equal "in_progress", game.reload.status
  end

  test "past kickoff without in-progress status does not show live details" do
    game = Game.create!(cfbd_id: 91_025, start: 1.hour.ago, period: "2", clock: "08:34")
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] [data-game-status]", count: 0
    game.update!(status: "scheduled")
    get game_path(game)
    assert_select "[data-matchup] [data-game-status]", count: 0
  end

  test "live games without score data show status beneath VS" do
    game = Game.create!(cfbd_id: 91_022, start: 1.hour.ago, status: "in_progress",
                        period: "2", clock: "08:34")
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] > span + [data-game-status]", text: "2nd Quarter · 08:34", count: 1
    assert_select "[data-matchup] > span", text: "VS", count: 1
    assert_select "[data-matchup] table[aria-label='Box score']", count: 0
    assert_select "[data-score]", count: 0
  end

  test "live games show period and clock beneath box score" do
    game = Game.create!(cfbd_id: 91_020, start: 1.hour.ago, status: "in_progress",
                        period: "2", clock: "08:34", away_points: 7, home_points: 3)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "2nd Quarter · 08:34", count: 1
    assert_select "[data-matchup-header] > p > time[data-kickoff][datetime=?]", game.start.iso8601
  end

  test "live game hero labels the end of the second quarter halftime" do
    game = Game.create!(cfbd_id: 91_024, start: 1.hour.ago, status: "in_progress",
                        period: "2", clock: "00:00", away_points: 7, home_points: 3)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "Halftime", count: 1
  end

  test "live games without period or clock omit status beneath box score" do
    game = Game.create!(cfbd_id: 91_017, start: 1.hour.ago, status: "in_progress",
                        away_points: 7, home_points: 3)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] table[aria-label='Box score']", count: 1
    assert_select "[data-game-status]", count: 0
  end

  test "live games with only a period show it beneath box score" do
    game = Game.create!(cfbd_id: 91_018, start: 1.hour.ago, status: "in_progress",
                        period: "2", away_points: 7, home_points: 3)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] table[aria-label='Box score']", count: 1
    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "2nd Quarter", count: 1
  end

  test "live overtime uses football terminology beneath the box score" do
    game = Game.create!(cfbd_id: 91_023, start: 1.hour.ago, status: "in_progress", period: "5", clock: "03:00",
                        away_points: 24, home_points: 24)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "Overtime · 03:00", count: 1
  end

  test "live games with only a clock show it beneath box score" do
    game = Game.create!(cfbd_id: 91_019, start: 1.hour.ago, status: "in_progress",
                        clock: "08:34", away_points: 7, home_points: 3)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] table[aria-label='Box score']", count: 1
    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "08:34", count: 1
  end

  test "completed games show final beneath box score" do
    game = Game.create!(cfbd_id: 91_006, start: 1.day.ago, completed: true,
                        period: "4", clock: "00:00", away_points: 21, home_points: 17)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] .overflow-x-auto + [data-game-status]", text: "FINAL", count: 1
    assert_select "[data-matchup-header] > p > time[data-kickoff][datetime=?]", game.start.iso8601
    assert_select "[data-matchup-header] > p", text: /·\s*TBD/
    assert_select "[data-matchup] tbody tr:first-child td:last-child", text: "21"
    assert_select "[data-matchup] tbody tr:last-child td:last-child", text: "17"
    assert_select "[data-team] [data-score]", count: 0
  end

  test "completed status without completed flag shows final" do
    game = Game.create!(cfbd_id: 91_007, start: 1.day.ago, completed: false, status: "completed")
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "[data-matchup] > span", text: "VS"
    assert_select "[data-matchup] > span", text: "VS"
    assert_select "[data-matchup] [data-game-status]", text: "FINAL"
    assert_equal "completed", game.reload.status
  end

  test "completed game without scores shows final under VS" do
    game = Game.create!(cfbd_id: 91_021, start: 1.day.ago, completed: true)
    sign_in_as users(:one)

    get game_path(game)

    assert_select "[data-matchup] > span + [data-game-status]", text: "FINAL", count: 1
    assert_select "[data-matchup-header] > p > time[data-kickoff][datetime=?] + span + [data-broadcast]", game.start.iso8601, text: "TBD"
  end

  test "malformed logo entries are ignored when selecting images and fallback" do
    away = Team.create!(cfbd_id: 91_008, school: "Away School",
                        logos: [ nil, "https://example.com/logos-dark/48/away.png", 42, "https://example.com/logos/48/away.png" ])
    home = Team.create!(cfbd_id: 91_009, school: "Home School", logos: [ 42, "", nil ])
    game = Game.create!(cfbd_id: 91_010, start: 1.day.from_now, away: away, home: home)
    sign_in_as users(:one)

    get game_path(game)

    assert_response :success
    assert_select "[data-team='away'] img[src='https://example.com/logos/48/away.png'][class~='size-12'][class~='sm:size-24'][class~='block'][class~='dark:hidden']", count: 1
    assert_select "[data-team='away'] img[src='https://example.com/logos-dark/48/away.png'][class~='size-12'][class~='sm:size-24'][class~='hidden'][class~='dark:block']", count: 1
    assert_select "[data-team='home'] img", count: 0
    assert_select "[data-team='home'] div[aria-hidden='true']", text: "H"
  end

  test "missing game returns not found" do
    sign_in_as users(:one)

    get game_path(Game.maximum(:id).to_i + 1)

    assert_response :not_found
  end

  test "anonymous visitor is redirected to sign in" do
    get game_path(1)

    assert_redirected_to new_session_path
  end
end
