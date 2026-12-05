require "test_helper"

class NavbarBrandTest < ActionDispatch::IntegrationTest
  test "brand is plain and scoreboard links appear in both navigation menus" do
    [ nil, users(:one) ].each do |user|
      sign_in_as(user) if user
      get root_path

      assert_response :success
      assert_select "header > div > div > div > svg[data-icon=mouthguard][aria-hidden=true] + span", text: "Mouthguard", count: 1
      assert_select "header a", text: "Mouthguard", count: 0
      assert_select "header nav[aria-label='Main navigation'] > a" do |links|
        assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
      assert_select "header details.sm\\:hidden:not([open]) > summary", text: "Open navigation menu", count: 1
      assert_select "header details.sm\\:hidden nav[aria-label='Mobile navigation'] > a" do |links|
        assert_equal %w[Scoreboard Games Picks Leaders Legends Threads], links.map(&:text)
        assert_equal root_path, links.first["href"]
      end
    end
  end

  test "authenticated bell sits between theme switch and menu with mobile and desktop dropdown styles" do
    sign_in_as users(:one)
    get root_path

    assert_response :success
    assert_select "header > div > div:last-child > button[data-theme-toggle] + turbo-cable-stream-source + details[data-close-on-outside] > summary[aria-label^='Notifications'] svg", count: 1
    assert_select "header > div > div:last-child > details[data-close-on-outside] + div" do |menu|
      assert_equal 1, menu.size
    end
    assert_select "header summary[aria-label^='Notifications'] + div[class*='inset-x-0'][class*='w-full'][class*='sm:w-80']", count: 1
    assert_select "header nav[aria-label='Main navigation'] a", text: "Notifications", count: 0
    assert_select "header nav[aria-label='Mobile navigation'] a", text: "Notifications", count: 0
    assert_select "header a[href=?]", notifications_path, text: "View all", count: 1
  end

  test "signed out navigation has no bell or notification menu" do
    get new_session_path

    assert_response :success
    assert_select "header summary[aria-label='Notifications']", count: 0
    assert_select "header a[href=?]", notifications_path, count: 0
  end
end
