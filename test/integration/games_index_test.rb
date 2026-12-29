require "test_helper"

class GamesIndexTest < ActionDispatch::IntegrationTest
  test "games grid features the earliest live game then the latest final with kickoff" do
    first = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                         start: 3.hours.ago, status: "in_progress")
    second = Game.create!(cfbd_id: first.cfbd_id + 1, season: Current.season,
                          start: 2.hours.ago, status: "in_progress")
    final = Game.create!(cfbd_id: second.cfbd_id + 1, season: Current.season,
                         start: 1.hour.ago, completed: true)
    sign_in_as users(:one)

    get games_path
    assert_select "[data-games-filter-target='cards'][data-controller='mobile-featured-scroll'] > a[data-featured='true']",
      count: 1, attributes: { id: "game_#{first.id}" }

    first.update!(completed: true)
    second.update!(status: "completed")
    get games_path
    assert_select "[data-games-filter-target='cards'] > a[data-featured='true']",
      count: 1, attributes: { id: "game_#{final.id}" }
  end

  test "games grid falls back to a final without kickoff and does not feature upcoming games" do
    unknown = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                           start: nil, status: "completed")
    upcoming = Game.create!(cfbd_id: unknown.cfbd_id + 1, season: Current.season, start: 1.day.from_now)
    sign_in_as users(:one)

    get games_path
    assert_select "[data-games-filter-target='cards'] > a[data-featured='true']",
      count: 1, attributes: { id: "game_#{unknown.id}" }
    assert_select "#game_#{unknown.id} time", text: "Kickoff TBD", count: 1

    unknown.update!(status: "scheduled")
    get games_path
    assert_select "[data-games-filter-target='cards'] > a[data-featured]", count: 0
    assert_select "#game_#{upcoming.id}", count: 1
  end

  test "game cards only label explicit in-progress games live" do
    missing_status = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                                  start: 2.hours.ago, status: nil)
    unknown = Game.create!(cfbd_id: missing_status.cfbd_id + 1, season: Current.season, start: 1.hour.ago, status: "scheduled")
    live = Game.create!(cfbd_id: unknown.cfbd_id + 1, season: Current.season, start: 1.hour.ago,
                        status: "in_progress", period: "2", clock: "00:00")
    final = Game.create!(cfbd_id: live.cfbd_id + 1, season: Current.season, start: 1.hour.ago, status: "completed")
    sign_in_as users(:one)

    get games_path

    [ missing_status, unknown ].each do |game|
      assert_select "#game_#{game.id}[data-scoreboard-status=upcoming] > span[data-game-status]", text: "", count: 1
    end
    assert_select "#game_#{live.id}[data-scoreboard-status=live] > span[data-game-status].mt-2.text-center.text-xs.font-bold.uppercase.tracking-widest.text-pine-700.dark\\:text-pine-400",
                  text: "Live · Halftime", count: 1
    assert_select "#game_#{final.id}[data-scoreboard-status=final] > span[data-game-status].mt-2.text-center.text-xs.font-bold.uppercase.tracking-widest.text-neutral-600.dark\\:text-neutral-300",
                  text: "Final", count: 1
  end

  test "shows a season schedule empty state without filters or cards" do
    Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season - 1, notes: "Old Bowl")
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "main h1", text: "Games"
    assert_select "main [role=status]", text: /No games yet this season.*Check back when the schedule is ready/m, count: 1
    assert_select "[data-controller='games-filter']", count: 0
    assert_select "[data-games-filter-target='cards']", count: 0
    assert_select "main", text: /Old Bowl/, count: 0
  end

  test "current-season games link to their pages with matchup details" do
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away School",
                        logos: [ "https://example.com/logos-dark/48/away.png", "https://example.com/logos/48/away.png" ])
    home = Team.create!(cfbd_id: away.cfbd_id + 1, school: "Home School", logos: [ "https://example.com/logos/48/home.png" ])
    start = Time.zone.local(2025, 12, 20, 18, 30)
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                        away: away, home: home, away_points: 0, home_points: 42,
                        notes: "Championship", start: start, tv: "ESPN")
    other = Game.create!(cfbd_id: game.cfbd_id + 1, season: Current.season - 1, notes: "Old Bowl")
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "turbo-cable-stream-source[channel='Turbo::StreamsChannel']", count: 2 do |sources|
      assert_equal [ CommentMention.notification_stream_for(users(:one)).join(":"), "games" ],
        sources.map { |source| Turbo.signed_stream_verifier.verified(source["signed-stream-name"]) }
    end
    assert_select "main a#game_#{game.id}.flex.flex-col.h-full[href=?][data-scoreboard-kickoff=?][data-scoreboard-status='upcoming'][data-bowl-title='Championship'][data-away-team-id=?][data-home-team-id=?][data-away-team-school='Away School'][data-home-team-school='Home School'][data-away-team-conference=''][data-home-team-conference='']", game_path(game), start.iso8601, away.id.to_s, home.id.to_s, count: 1 do
      assert_select "h2.text-center", text: "Championship"
      assert_select "div.mt-auto", count: 1 do
        assert_select "div.grid[class~='grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)]']", count: 1 do
          assert_select "div.flex.flex-col.items-center", count: 2
          assert_select "div.flex.flex-col.items-center:first-child" do
            assert_select "img[src='https://example.com/logos/48/away.png'][alt=''][class~='block'][class~='dark:hidden']", count: 1
            assert_select "img[src='https://example.com/logos-dark/48/away.png'][alt=''][class~='hidden'][class~='dark:block'] + span", text: "Away School"
            assert_select "span + span", count: 0
          end
          assert_select "[data-game-scoreline].self-center:nth-child(2)", text: "0 – 42", count: 1
          assert_select "div.flex.flex-col.items-center:nth-child(3)" do
            assert_select "img[src='https://example.com/logos/48/home.png'][alt=''][class~='size-10']:not([class~='dark:hidden']) + span", text: "Home School"
            assert_select "img[src='https://example.com/logos/48/home.png']", count: 1
            assert_select "span + span", count: 0
          end
        end
        assert_select "div.flex.flex-wrap.items-center.justify-center > time[data-controller='local-time'][datetime=?]",
                      start.iso8601, text: /Dec 20, 2025 at 6:30 PM/, count: 1
        assert_select "div.flex.flex-wrap.items-center.justify-center > time + span[aria-hidden='true']", text: "·", count: 1
        assert_select "div.flex.flex-wrap.items-center.justify-center > span:last-child", text: "ESPN", count: 1
      end
    end
    assert_select "main a[href=?]", game_path(other), count: 0
    assert_select "main", text: /Old Bowl/, count: 0
  end

  test "teams with only a dark logo keep that logo visible in both modes" do
    team = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Dark Only",
                        logos: [ "https://example.com/logos-dark/48/only.png" ])
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, start: 1.day.from_now, away: team)
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "main a[href=?]", game_path(game), count: 1 do
      assert_select "img[src='https://example.com/logos-dark/48/only.png']:not([class~='dark:hidden']) + span",
                    text: "Dark Only"
      assert_select "img[src='https://example.com/logos-dark/48/only.png']", count: 1
    end
  end

  test "game cards skip malformed logos and show valid logos after them" do
    team = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away School",
                        logos: [ nil, 42, "", "https://example.com/logos/48/away.png" ])
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                        start: 1.day.from_now, away: team)
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "#game_#{game.id} img[src='https://example.com/logos/48/away.png'][class~='size-10']", count: 1
    assert_select "#game_#{game.id} img", count: 1
  end

  test "games without optional details still render a useful link" do
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, start: 1.day.from_now, notes: "  ")
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "main a.flex.flex-col.h-full[href=?]", game_path(game), count: 1 do
      assert_select "h2.text-center", text: "Game"
      assert_select "div.mt-auto", count: 1 do
        assert_select "div.grid.grid-cols-2", count: 1 do
          assert_select "div.flex.flex-col.items-center", count: 2
          assert_select "div.flex.flex-col.items-center:first-child > span", text: "TBD"
          assert_select "div.flex.flex-col.items-center:last-child > span", text: "TBD"
          assert_select "span + span", count: 0
        end
        assert_select "[data-game-scoreline]", count: 0
        assert_select "div.flex.flex-wrap.items-center.justify-center" do
          assert_select "span", text: "TBD", count: 1
          assert_select "span", text: "·", count: 1
        end
      end
      assert_select "img", count: 0
    end
  end

  test "card schedule shows kickoff and TBD when TV is missing" do
    start = Time.zone.local(2025, 12, 20, 18, 30)
    without_tv = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, start: start)
    sign_in_as users(:one)

    get games_path

    assert_select "#game_#{without_tv.id} div.flex.flex-wrap.items-center.justify-center" do
      assert_select "time[datetime=?][data-controller='local-time'] + span[aria-hidden='true']", start.iso8601, text: "·", count: 1
      assert_select "span:last-child", text: "TBD", count: 1
    end
  end

  test "game cards omit ERADM while retaining other channels" do
    mixed = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, start: 1.day.from_now, tv: "ESPN, ERADM")
    piped = Game.create!(cfbd_id: mixed.cfbd_id + 1, season: Current.season, start: 1.day.from_now, tv: "ESPN | ERADM")
    sole = Game.create!(cfbd_id: piped.cfbd_id + 1, season: Current.season, start: 1.day.from_now, tv: "eradm")
    sign_in_as users(:one)

    get games_path

    assert_select "#game_#{mixed.id} div.flex.flex-wrap.items-center.justify-center > span:last-child", text: "ESPN", count: 1
    assert_select "#game_#{piped.id} div.flex.flex-wrap.items-center.justify-center > span:last-child", text: "ESPN", count: 1
    assert_select "#game_#{sole.id} div.flex.flex-wrap.items-center.justify-center > span:last-child", text: "TBD", count: 1
  end

  test "one-sided scores show the known score and a dash for the missing side" do
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                        start: 1.day.from_now, home_points: 29)
    sign_in_as users(:one)

    get games_path

    assert_response :success
    assert_select "main a#game_#{game.id}" do
      assert_select "div.grid > [data-game-scoreline].self-center:nth-child(2)", text: "– – 29", count: 1
    end
  end

  test "filters offer unique current-season titles and teams with unchecked options and card IDs" do
    away = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Away School", conference: "Atlantic")
    home = Team.create!(cfbd_id: away.cfbd_id + 1, school: "Home School", conference: "Pacific")
    twin = Team.create!(cfbd_id: home.cfbd_id + 1, school: "Home School", conference: "Pacific")
    first = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                         start: 1.day.from_now, notes: "Shared Bowl", away: away, home: home)
    second = Game.create!(cfbd_id: first.cfbd_id + 1, season: Current.season,
                          start: 1.day.from_now, notes: "Shared Bowl", away: away, home: twin)
    unnamed = Game.create!(cfbd_id: second.cfbd_id + 1, season: Current.season, start: 1.day.from_now, notes: " ")
    Game.create!(cfbd_id: unnamed.cfbd_id + 1, season: Current.season - 1,
                 notes: "Old Bowl", away: Team.create!(cfbd_id: twin.cfbd_id + 1, school: "Old Team", conference: "Old Conference"))
    sign_in_as users(:one)

    assert_no_difference "Game.count" do
      get games_path
    end

    assert_response :success
    assert_select "[data-controller='games-filter'][data-action*='keydown.esc->games-filter#close']", count: 1
    assert_select "[data-games-filter-target='controls'][class~='hidden'][class~='sm:flex']", count: 1
    assert_select "[data-games-filter-target='cards']", count: 1
    { "bowl" => "Bowls", "team" => "Teams", "conference" => "Conferences" }.each do |axis, plural|
      assert_select "label[for='games-#{axis}-search']", count: 0
      assert_select "input#games-#{axis}-search[type=search][placeholder='Filter #{plural}'][aria-label='Filter #{plural}'][aria-controls='games-#{axis}-options'][aria-expanded=false][class~='min-w-44'][class~='w-40'][class~='max-w-full'][data-action*='input->games-filter#search']", count: 1
      assert_select "#games-#{axis}-search.rounded.border.border-neutral-300.bg-white.dark\\:border-neutral-600.dark\\:bg-neutral-900", count: 1
      assert_select "#games-#{axis}-options[hidden][data-games-filter-target='#{axis}Dropdown'][class~='w-full'][class~='min-w-44'].rounded.border.border-neutral-300.bg-white.dark\\:border-neutral-600.dark\\:bg-neutral-900", count: 1
      assert_select "[data-games-filter-target='#{axis}Count']", count: 0
      assert_select "div.relative.min-w-0 > input#games-#{axis}-search:not([class~='pr-7'])", count: 1
      assert_select "[data-games-filter-target='#{axis}Option'] input[checked]", count: 0
    end
    assert_select "[data-games-filter-target='controls'] > button:last-child[hidden][type=button][aria-label='Clear all filters'][data-games-filter-target='clearAll'][data-action='click->games-filter#clearAll'] svg.size-4 path[d='M18 6l-12 12'] + path[d='M6 6l12 12']", count: 1
    assert_select "button[data-axis]", count: 0
    assert_select "#games-bowl-options[class~='left-0']", count: 1
    %w[team conference].each do |axis|
      assert_select "#games-#{axis}-options[class~='right-0']", count: 1
    end
    assert_select "[data-games-filter-target='bowlOption']", text: "Shared Bowl", count: 1
    assert_select "[data-games-filter-target='bowlOption'] input[value='Game']", count: 1
    assert_select "[data-games-filter-target='bowlOption']", text: "Old Bowl", count: 0
    assert_select "[data-games-filter-target='teamOption'] input[value='#{away.id}']", count: 1
    [ home, twin ].each do |team|
      assert_select "[data-games-filter-target='teamOption']", text: "Home School (#{team.id})", count: 1
      assert_select "[data-games-filter-target='teamOption'] input[value='#{team.id}']", count: 1
    end
    assert_select "[data-games-filter-target='teamOption']", text: "Old Team", count: 0
    assert_select "[data-games-filter-target='teamOption'][hidden] input[type=checkbox][data-action='change->games-filter#update']", count: 3
    %w[Atlantic Pacific].each do |conference|
      assert_select "[data-games-filter-target='conferenceOption'] input[value='#{conference}']", count: 1
    end
    assert_select "[data-games-filter-target='conferenceOption'] input[value='Old Conference']", count: 0
    assert_select "[data-games-filter-target='conferenceOption'][hidden] input[type=checkbox][data-action='change->games-filter#update']", count: 2
    assert_select "a#game_#{first.id}[data-games-filter-target=gameCard][data-bowl-title='Shared Bowl'][data-away-team-id='#{away.id}'][data-away-team-school='Away School'][data-away-team-conference='Atlantic'][data-home-team-id='#{home.id}'][data-home-team-school='Home School'][data-home-team-conference='Pacific']", count: 1
    assert_select "a#game_#{second.id}[data-games-filter-target=gameCard][data-bowl-title='Shared Bowl'][data-away-team-id='#{away.id}'][data-home-team-id='#{twin.id}']", count: 1
    assert_select "a#game_#{unnamed.id}[data-games-filter-target=gameCard][data-bowl-title='Game']", count: 1
    assert_select "a#game_#{unnamed.id}[data-away-team-id]:not([data-away-team-id=''])", count: 0
    assert_select "a#game_#{unnamed.id}[data-away-team-conference=''][data-home-team-conference='']", count: 1
  end

  test "fallback Team labels are disambiguated against actual Team schools" do
    unnamed = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "")
    named = Team.create!(cfbd_id: unnamed.cfbd_id + 1, school: "Team")
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                        start: 1.day.from_now, away: unnamed, home: named)
    sign_in_as users(:one)

    get games_path

    [ unnamed, named ].each do |team|
      assert_select "[data-games-filter-target='teamOption']", text: "Team (#{team.id})", count: 1
      assert_select "a#game_#{game.id}[data-#{team == unnamed ? 'away' : 'home'}-team-id='#{team.id}'][data-#{team == unnamed ? 'away' : 'home'}-team-school='Team']", count: 1
    end
  end

  test "blank conferences do not become filter options" do
    team = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Independent", conference: "  ")
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season, start: 1.day.from_now, home: team)
    sign_in_as users(:one)

    get games_path

    assert_select "[data-games-filter-target='conferenceOption']", count: 0
    assert_select "a#game_#{game.id}[data-home-team-conference=''][data-away-team-conference='']", count: 1
  end

  test "replacement card exposes updated title and team data" do
    old_team = Team.create!(cfbd_id: Team.maximum(:cfbd_id).to_i + 1, school: "Old Team")
    new_team = Team.create!(cfbd_id: old_team.cfbd_id + 1, school: "New Team", conference: "New Conference")
    game = Game.create!(cfbd_id: Game.maximum(:cfbd_id).to_i + 1, season: Current.season,
                        start: 1.day.from_now, notes: "Old Bowl", home: old_team)
    game.update!(notes: "New Bowl", home: new_team)

    card = Nokogiri::HTML.fragment(ApplicationController.render(partial: "games/game_card", locals: { game: game }))
    assert_equal "New Bowl", card.at_css("a")["data-bowl-title"]
    assert_equal new_team.id.to_s, card.at_css("a")["data-home-team-id"]
    assert_equal "New Team", card.at_css("a")["data-home-team-school"]
    assert_equal "New Conference", card.at_css("a")["data-home-team-conference"]
  end

  test "anonymous visitors are redirected to sign in" do
    get games_path

    assert_redirected_to new_session_path
  end
end
