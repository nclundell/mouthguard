require "test_helper"

class GamesHelperTest < ActionView::TestCase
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
