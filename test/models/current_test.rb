require "test_helper"

class CurrentTest < ActiveSupport::TestCase
  test "season returns an integer" do
    assert_kind_of Integer, Current.season
  end
end
