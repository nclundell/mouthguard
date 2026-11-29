require "test_helper"

class NavbarBrandTest < ActionDispatch::IntegrationTest
  test "brand is plain and dashboard links appear in both navigation menus" do
    [nil, users(:one)].each do |user|
      sign_in_as(user) if user
      get root_path

      assert_response :success
      assert_select "header > div > div > div > svg[data-icon=mouthguard][aria-hidden=true] + span", text: "Mouthguard", count: 1
      assert_select "header a", text: "Mouthguard", count: 0
      assert_select "header nav[aria-label='Main navigation'] > a" do |links|
        assert_equal %w[Dashboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
      assert_select "header details.sm\\:hidden:not([open]) > summary", text: "Open navigation menu", count: 1
      assert_select "header details.sm\\:hidden nav[aria-label='Mobile navigation'] > a" do |links|
        assert_equal %w[Dashboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
    end
  end
end
