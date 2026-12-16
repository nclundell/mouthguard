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
end
