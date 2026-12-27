require "application_system_test_case"

class GameChatTest < ApplicationSystemTestCase
  test "game chat scrolls internally while the composer remains reachable on a narrow screen" do
    game = Game.create!(cfbd_id: 93_001, start: 1.day.from_now)
    10.times do |index|
      game.comments.create!(user: users(:one), body: "Chat message #{index} " * 8)
    end

    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_current_path root_path
    visit game_path(game)

    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 375, height: 667, deviceScaleFactor: 1, mobile: false)
    assert_equal 375, evaluate_script("innerWidth")
    assert_equal 667, evaluate_script("innerHeight")
    assert_selector "body.game-show-layout section#comments.game-chat #comments_list > li", count: 10
    assert_selector "section#comments.game-chat form.threads-composer lexxy-editor.comment-composer"
    post_button = find("section#comments.game-chat form.threads-composer input[type=submit]", text: nil)
    assert_equal "Post comment", post_button.value

    scroll = evaluate_script(<<~JS)
      (() => {
        const feed = document.querySelector("#comments_feed");
        const message = feed.querySelector("#comments_list > li");
        const composer = document.querySelector("form.threads-composer");
        feed.scrollTop = 0;
        const before = {
          scrollTop: feed.scrollTop,
          messageTop: message.getBoundingClientRect().top,
          composerTop: composer.getBoundingClientRect().top,
          pageScrollY: window.scrollY
        };
        feed.scrollTop = feed.clientHeight;
        return {
          overflowY: getComputedStyle(feed).overflowY,
          scrollHeight: feed.scrollHeight,
          clientHeight: feed.clientHeight,
          before,
          after: {
            scrollTop: feed.scrollTop,
            messageTop: message.getBoundingClientRect().top,
            composerTop: composer.getBoundingClientRect().top,
            pageScrollY: window.scrollY
          }
        };
      })()
    JS
    assert_includes %w[auto scroll], scroll.fetch("overflowY")
    assert_operator scroll.fetch("scrollHeight"), :>, scroll.fetch("clientHeight"),
      "chat messages should overflow the feed rather than stretching it"
    before = scroll.fetch("before")
    after = scroll.fetch("after")
    assert_operator after.fetch("scrollTop"), :>, before.fetch("scrollTop"), "feed should scroll"
    assert_operator after.fetch("messageTop"), :<, before.fetch("messageTop"), "messages should move inside the feed"
    assert_equal before.fetch("composerTop"), after.fetch("composerTop"), "composer should not move with feed content"
    assert_equal before.fetch("pageScrollY"), after.fetch("pageScrollY"), "feed scroll should not scroll the page"

    # Scrolling to the button must finish before checking geometry, even with smooth scrolling enabled.
    execute_script("document.documentElement.style.scrollBehavior = 'smooth'")
    execute_script("arguments[0].scrollIntoView({ behavior: 'instant', block: 'end' })", post_button)
    geometry = evaluate_script(<<~JS)
      (() => {
        const panel = document.querySelector("section#comments.game-chat").getBoundingClientRect();
        const editor = document.querySelector("lexxy-editor.comment-composer").getBoundingClientRect();
        const button = document.querySelector("form.threads-composer input[type=submit]").getBoundingClientRect();
        const inside = (child) => child.top >= panel.top && child.bottom <= panel.bottom &&
          child.left >= panel.left && child.right <= panel.right;
        return {
          editorInsidePanel: inside(editor),
          buttonInsidePanel: inside(button),
          button: button.toJSON(),
          viewport: { width: innerWidth, height: innerHeight, scrollY }
        };
      })()
    JS

    assert geometry.fetch("editorInsidePanel"), "editor should stay inside the rounded chat panel"
    assert geometry.fetch("buttonInsidePanel"), "Post button should stay inside the rounded chat panel"
    button = geometry.fetch("button")
    viewport = geometry.fetch("viewport")
    tolerance = 1 # CSS pixel; accommodates subpixel rounding at the viewport edge.
    assert button.fetch("top") >= -tolerance && button.fetch("bottom") <= viewport.fetch("height") + tolerance &&
      button.fetch("left") >= -tolerance && button.fetch("right") <= viewport.fetch("width") + tolerance,
      "Post button should be within #{tolerance} CSS px of viewport bounds: #{geometry.inspect}"
  end
end
