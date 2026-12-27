require "test_helper"

class GamesHelperTest < ActionView::TestCase
  test "card status gives completed games priority over live games" do
    game = Game.new(status: "in_progress")
    assert_equal "live", game_card_status(game)
    game.completed = true
    assert_equal "final", game_card_status(game)
    game.completed = false
    game.status = "completed"
    assert_equal "final", game_card_status(game)
    game.status = "scheduled"
    assert_equal "upcoming", game_card_status(game)
  end

  test "card status label and text classes match final, live, and upcoming states" do
    game = Game.new(status: "in_progress", period: "2", clock: "00:00")
    assert_equal "Live · Halftime", game_card_status_label(game)
    assert_equal "text-pine-700 dark:text-pine-400", game_card_status_text_class(game)

    game.completed = true
    assert_equal "Final", game_card_status_label(game)
    assert_equal "text-neutral-600 dark:text-neutral-300", game_card_status_text_class(game)

    game.completed = false
    game.status = "scheduled"
    assert_nil game_card_status_label(game)
    assert_nil game_card_status_text_class(game)
  end

  test "card scoreline retains zero scores and marks only missing scores" do
    game = Game.new
    assert_nil game_card_scoreline(game)
    game.away_points = 0
    assert_equal "0 – –", game_card_scoreline(game)
    game.home_points = 42
    assert_equal "0 – 42", game_card_scoreline(game)
  end

  test "card logos prefer a light logo with its matching dark variant" do
    team = Team.new(logos: [ "https://example.com/logos-dark/away.png", "https://example.com/logos/away.png" ])
    assert_equal [
      [ team.logos.last, "size-10 object-contain block dark:hidden" ],
      [ team.logos.first, "hidden size-10 object-contain dark:block" ]
    ], game_card_logo_variants(team)
    assert_equal [ [ team.logos.first, "size-10 object-contain " ] ],
                 game_card_logo_variants(Team.new(logos: [ team.logos.first ]))
    assert_empty game_card_logo_variants(nil)
  end

  test "logo variants ignore malformed entries and retain hero sizing" do
    team = Team.new(logos: [ nil, 42, "", "https://example.com/logos-dark/away.png",
                             "https://example.com/logos/away.png" ])
    assert_equal [
      [ "https://example.com/logos/away.png", "size-12 sm:size-24 object-contain block dark:hidden" ],
      [ "https://example.com/logos-dark/away.png", "hidden size-12 sm:size-24 object-contain dark:block" ]
    ], game_card_logo_variants(team, size_classes: "size-12 sm:size-24")
    assert_equal [ [ "https://example.com/logos-dark/away.png", "size-10 object-contain " ] ],
                 game_card_logo_variants(Team.new(logos: [ nil, team.logos[3] ]))
    assert_empty game_card_logo_variants(Team.new(logos: [ 42, "", nil ]))
  end

  test "card kickoff uses an ISO timestamp and readable label" do
    start = Time.zone.local(2025, 12, 20, 18, 30)
    game = Game.new(start: start)
    assert_equal start.iso8601, game_card_kickoff(game)
    assert_equal "Dec 20, 2025 at 6:30 PM", game_card_kickoff_label(game)

    game.start = nil
    assert_nil game_card_kickoff(game)
  end

  test "card TV excludes only ERADM channels and falls back to TBD" do
    game = Game.new(tv: "ESPN, eRaDm, ERADM Sports")
    assert_equal "ESPN, ERADM Sports", game_card_tv(game)
    assert_equal "ESPN, ERADM Sports", game_tv_label(game)

    game.tv = "ESPN | ERADM"
    assert_equal "ESPN", game_card_tv(game)
    assert_equal "ESPN", game_tv_label(game)

    game.tv = " eradm "
    assert_equal "TBD", game_card_tv(game)
    assert_nil game_tv_label(game)
  end

  test "labels numeric quarters and overtime and preserves provider text" do
    assert_equal [ "1st Quarter", "2nd Quarter", "3rd Quarter", "4th Quarter" ],
                 (1..4).map { |period| game_period_label(period.to_s) }
    assert_equal "Overtime", game_period_label("5")
    assert_equal "2OT", game_period_label("6")
    assert_equal "6OT", game_period_label("10")
    assert_equal "Overtime", game_period_label("OT")
    assert_equal "Halftime", game_period_label("Half")
    assert_equal "End of game", game_period_label("End of game")
    assert_nil game_period_label(nil)
  end

  test "infers halftime only at the end of the second quarter" do
    assert_equal "Halftime", game_period_status_label(2, clock: "00:00")
    assert_equal "Halftime", game_period_status_label("2", clock: " 0:00 ")
    assert_equal "2nd Quarter", game_period_status_label("2", clock: "00:05")
    assert_equal "2nd Quarter", game_period_status_label("2", clock: nil)
    { "1" => "1st Quarter", "3" => "3rd Quarter", "4" => "4th Quarter" }.each do |period, label|
      assert_equal label, game_period_status_label(period, clock: "00:00")
    end
    assert_equal "Halftime", game_period_status_label("Half", clock: nil)
  end

  test "status parts omit the halftime clock but retain other clocks" do
    assert_equal [ "Halftime" ], game_period_status_parts("2", clock: "00:00")
    assert_equal [ "Halftime" ], game_period_status_parts("Half", clock: "12:00")
    assert_equal [ "2nd Quarter", "00:05" ], game_period_status_parts("2", clock: "00:05")
    assert_equal [ "Overtime", "00:00" ], game_period_status_parts("5", clock: "00:00")
    assert_equal [ "08:34" ], game_period_status_parts(nil, clock: "08:34")
  end
end
