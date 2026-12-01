require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "name prefers display name over full name" do
    user = User.new(display_name: "Pat", first_name: "Sam", last_name: "Example", email_address: "sam@example.com")

    assert_equal "Pat", user.name
  end

  test "name uses full name when display name is blank" do
    user = User.new(display_name: " ", first_name: "Sam", last_name: "Example", email_address: "sam@example.com")

    assert_equal "Sam Example", user.name
  end

  test "name falls back to Player when name fields are missing or blank" do
    user = User.new(email_address: "sam@example.com")
    assert_equal "Player", user.name

    user.assign_attributes(display_name: " ", first_name: " ", last_name: "")
    assert_equal "Player", user.name
  end

  test "downcases and strips email_address" do
    user = User.new(email_address: " DOWNCASED@EXAMPLE.COM ")
    assert_equal("downcased@example.com", user.email_address)
  end

  test "email address is required and unique" do
    user = User.new(email_address: "", password: "password")
    assert_not user.valid?
    assert_includes user.errors[:email_address], "can't be blank"

    user.email_address = " ONE@EXAMPLE.COM "
    assert_not user.valid?
    assert_includes user.errors[:email_address], "has already been taken"
  end

  test "email address must have valid format" do
    user = User.new(email_address: "not-an-email", password: "password")

    assert_not user.valid?
    assert_includes user.errors[:email_address], "is invalid"
  end
end
