require "test_helper"

class CommentsStylesTest < ActiveSupport::TestCase
  test "only the first comment's leading separator is hidden and composer borders remain editor-only" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    comment = Rails.root.join("app/views/shared/_comment.html.erb").read
    composer = Rails.root.join("app/views/shared/_comments.html.erb").read

    assert_match(/#comments_list > li:first-child > hr\s*\{\s*display: none;\s*\}/, css)
    assert_no_match(/border-b|last:border-0|last:pb-0/, comment)
    assert_no_match(/\.threads-composer\s*\{[^}]*border-top:/m, css)
    assert_match(/class: "comment-composer[^"]* border border-pine-600\/40/, composer)
  end

  test "Threads and game chat composers use two Lexxy rows on desktop and one on mobile without changing other composers" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read

    desktop = css.split("@media (max-width: 639px)", 2).first
    mobile = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)

    assert_match(/section:is\(\.threads-comments, \.game-chat\) lexxy-editor\.comment-composer \{\s*--lexxy-editor-rows: 2lh;\s*\}/, desktop)
    assert mobile, "Expected mobile-only comment composer rules"
    assert_match(/section\.threads-comments lexxy-editor\.comment-composer \{\s*--lexxy-editor-rows: 1lh;\s*\}/, mobile[1])
    assert_match(/section\.game-chat lexxy-editor\.comment-composer \{\s*--lexxy-editor-rows: 1lh;\s*\}/, mobile[1])
    assert_no_match(/section\[data-comments\] lexxy-editor\.comment-composer\s*\{[^}]*--lexxy-editor-rows:/m, css)
  end

  test "comment composer leaves the Lexxy toolbar unmodified on mobile" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    mobile_rules = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)

    assert mobile_rules, "Expected mobile-only comment composer rules"
    assert_match(/section\.threads-comments lexxy-editor\.comment-composer \{\s*--lexxy-editor-rows: 1lh;\s*\}/, mobile_rules[1])
    assert_match(/section\.game-chat lexxy-editor\.comment-composer \{\s*--lexxy-editor-rows: 1lh;\s*\}/, mobile_rules[1])
    assert_no_match(/lexxy-toolbar|data-command=/, css)
  end

  test "short mobile Threads viewports can scroll to the composer without expanding the feed" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    mobile = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)[1]

    assert_match(/body\.threads-layout \{[^}]*height: 100dvh;[^}]*overflow-y: auto;[^}]*display: flex;/m, mobile)
    assert_match(/body\.threads-layout section\.threads-comments \{[^}]*display: flex;[^}]*overflow: visible;/m, mobile)
    assert_match(/\.threads-feed \{[^}]*flex: 1 1 0;[^}]*min-height: 12rem;[^}]*overflow-y: auto;/m, mobile)
    assert_match(/body\.threads-layout section\.threads-comments \.threads-composer \{[^}]*flex: none;/m, mobile)
    assert_no_match(/@media \(max-width: 639px\) and \(max-height:/, css)
  end

  test "Threads order controller scrolls before paint and follows growing content only near the feed bottom" do
    js = Rails.root.join("app/javascript/controllers/threads_order_controller.js").read

    assert_includes js, "this.followLatest = this.pageValue === 1"
    assert_includes js, "const feedChanged = feed !== this.feed"
    assert_includes js, 'getComputedStyle(feed).overflowY !== "auto"'
    assert_includes js, "feed.scrollTop = this.followLatest ? feed.scrollHeight : oldScrollTop"
    assert_includes js, "this.feed.scrollHeight - this.feed.clientHeight - this.feed.scrollTop <= 80"
    assert_includes js, "this.feed?.removeEventListener(\"scroll\", this.onFeedScroll)"
    assert_no_match(/requestAnimationFrame/, js)
    assert_match(/this\.syncScroll\(feed, oldScrollTop\)/, js)
    assert_match(/new ResizeObserver/, js)
    assert_match(/this\.resizeObserver\.observe\(list\)/, js)
  end

  test "desktop Threads and game chat size to content up to the available viewport with docked composers" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    desktop = css.match(/@media \(min-width: 640px\) \{(.*?)\n\}/m)

    assert desktop
    assert_match(/section:is\(\.threads-comments, \.game-chat\) \{[^}]*display: flex;[^}]*flex-direction: column;/m, desktop[1])
    assert_match(/section:is\(\.threads-comments, \.game-chat\) \.threads-feed \{[^}]*flex: 1 1 auto;[^}]*min-height: 0;[^}]*overflow-y: auto;/m, desktop[1])
    assert_match(/section:is\(\.threads-comments, \.game-chat\) \.threads-composer \{[^}]*flex: none;/m, desktop[1])
    assert_match(/body\.threads-layout \{[^}]*height: 100dvh;[^}]*min-height: 0;[^}]*overflow-y: auto;[^}]*display: flex;/m, desktop[1])
    assert_match(/body\.threads-layout > main \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, desktop[1])
    assert_match(/body\.threads-layout > main > section\[aria-labelledby="threads-games-heading"\] \{[^}]*flex: none;/m, desktop[1])
    assert_match(/body\.threads-layout section\.threads-comments \{[^}]*flex: 0 1 auto;[^}]*min-height: 0;[^}]*overflow: visible;/m, desktop[1])
    assert_no_match(/max-height:/, desktop[1].match(/body\.threads-layout section\.threads-comments \{([^}]*)\}/)[1])
    assert_no_match(/section\.threads-comments \{[^}]*(?<!max-)height: 70dvh;|section\.threads-comments \{[^}]*min-height: 24rem;/m, desktop[1])
  end

  test "desktop game show sizes the chat to available space without changing pick sidebar scrolling" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    desktop = css.match(/@media \(min-width: 640px\) \{(.*?)\n\}/m)[1]

    assert_match(/body\.game-show-layout \{[^}]*height: 100dvh;[^}]*min-height: 0;[^}]*overflow-y: auto;[^}]*display: flex;[^}]*flex-direction: column;/m, desktop)
    assert_match(/body\.game-show-layout > header \{[^}]*flex: none;/m, desktop)
    assert_match(/body\.game-show-layout > main \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, desktop)
    assert_match(/body\.game-show-layout \[data-picks-layout\] \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, desktop)
    assert_match(/body\.game-show-layout \[data-game-content\] \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, desktop)
    assert_match(/body\.game-show-layout \[data-game-content\] > section\[id\^="game_hero_"\] \{[^}]*flex: none;/m, desktop)
    assert_match(/body\.game-show-layout section\.game-chat \{[^}]*flex: 0 1 auto;[^}]*min-height: 0;[^}]*overflow: visible;/m, desktop)
    assert_no_match(/max-height:/, desktop.match(/body\.game-show-layout section\.game-chat \{([^}]*)\}/)[1])
    assert_no_match(/body\.game-show-layout section\.game-chat \.threads-feed \{/, desktop)
    assert_no_match(/\[data-picks-side(?:[^\{]*)\{[^}]*overflow(?:-y)?:/m, css)
  end

  test "desktop chats grow with sparse feeds but keep the heading and composer when busy feeds scroll" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    desktop = css.match(/@media \(min-width: 640px\) \{(.*?)\n\}/m)[1]
    rule = ->(selector) { desktop.match(/#{Regexp.escape(selector)} \{([^}]*)\}/)[1] }
    threads = rule.call("body.threads-layout section.threads-comments")
    game = rule.call("body.game-show-layout section.game-chat")
    feed = rule.call("section:is(.threads-comments, .game-chat) .threads-feed")

    %w[flex min-height overflow].each do |property|
      assert_equal threads.match(/#{property}: ([^;]+);/)[1], game.match(/#{property}: ([^;]+);/)[1]
    end
    assert_match(/flex: 0 1 auto;/, threads)
    assert_match(/min-height: 0;/, threads)
    assert_match(/min-height: 0;/, game)
    assert_no_match(/max-height:/, threads + game)
    assert_match(/overflow: visible;/, threads)
    assert_match(/overflow: visible;/, game)
    assert_match(/display: flex;[^}]*flex-direction: column;/m, rule.call("section:is(.threads-comments, .game-chat)"))
    assert_match(/flex: 1 1 auto;[^}]*min-height: 0;[^}]*overflow-y: auto;/m, feed)
    assert_match(/flex: none;/, rule.call("section:is(.threads-comments, .game-chat) .threads-composer"))
    assert_no_match(/grid-template-rows:/, rule.call("section:is(.threads-comments, .game-chat)"))
    assert_no_match(/min-height: min-content;/, threads + game)
    assert_no_match(/contain:\s*size/, feed)
    comments = Rails.root.join("app/views/shared/_comments.html.erb").read
    assert_match(/<div class="comments-header[^"]*">.*id="comments-heading"[^>]*>Trash Talk<\/(?:h1|div)>.*<\/div>\s*<%= render "shared\/comments_feed"[^%]*%>\s*<%= form_with[^%]*threads-composer/m, comments)
    assert_no_match(/(?<!max-)height:\s*(?:70dvh|24rem);|min-height:\s*24rem;/, threads + game)
  end

  test "large desktop game show keeps the three-column picks grid while center chat fills its row" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    game = Rails.root.join("app/views/games/show.html.erb").read
    side = Rails.root.join("app/views/games/_pick_side.html.erb").read
    large = css.match(/@media \(min-width: 1024px\) \{(.*?)\n\}/m)

    assert large, "Expected a large-desktop grid override"
    assert_match(/lg:grid-cols-\[minmax\(0,1fr\)_minmax\(0,3fr\)_minmax\(0,1fr\)\]/, game)
    assert_match(/body\.game-show-layout \[data-picks-layout\] \{[^}]*display: grid;[^}]*grid-template-rows: minmax\(0, 1fr\);[^}]*align-items: start;/m, large[1])
    assert_match(/body\.game-show-layout \[data-game-content\] \{[^}]*align-self: stretch;/m, large[1])
    assert_no_match(/\[data-picks-side(?:[^\{]*)\{[^}]*overflow(?:-y)?:/m, css)
    assert_no_match(/overflow-(?:y-)?(?:auto|hidden)/, side.match(/<aside data-picks-side[^>]*>/)[0])
  end

  test "short desktop Threads and game shows return to page scrolling without capped chats" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    short = css.match(/@media \(min-width: 640px\) and \(max-height: 900px\) \{(.*?)\n\}/m)

    assert short, "Expected a short desktop viewport fallback"
    rules = short[1]
    assert_match(/body\.game-show-layout \{[^}]*height: auto;[^}]*min-height: 100dvh;[^}]*overflow: visible;[^}]*display: block;/m, rules)
    assert_match(/body\.threads-layout \{[^}]*height: auto;[^}]*min-height: 100dvh;[^}]*overflow: visible;[^}]*display: block;/m, rules)
    assert_match(/body\.game-show-layout > main \{[^}]*flex: none;[^}]*display: block;/m, rules)
    assert_match(/body\.game-show-layout \[data-picks-layout\] \{[^}]*flex: none;[^}]*display: grid;[^}]*grid-template-rows: auto;[^}]*align-items: start;/m, rules)
    assert_match(/body\.game-show-layout \[data-game-content\] \{[^}]*flex: none;[^}]*display: block;/m, rules)
    game_chat = rules.match(/body\.game-show-layout section\.game-chat \{([^}]*)\}/)[1]
    assert_match(/flex: none;[^}]*min-height: 0;[^}]*overflow: visible;/m, game_chat)
    assert_no_match(/max-height:/, game_chat)
    assert_match(/body\.threads-layout \{[^}]*height: auto;[^}]*overflow: visible;[^}]*display: block;/m, rules)
    assert_match(/body\.threads-layout > main \{[^}]*display: block;/m, rules)
    threads_chat = rules.match(/body\.threads-layout section\.threads-comments \{([^}]*)\}/)[1]
    assert_match(/flex: none;[^}]*min-height: 0;[^}]*overflow: visible;/m, threads_chat)
    assert_no_match(/max-height:/, threads_chat)
    assert_match(/section:is\(\.threads-comments, \.game-chat\) \.threads-feed \{[^}]*flex: 1 1 auto;[^}]*min-height: 0;[^}]*overflow-y: auto;/m, css)
    assert_no_match(/section:is\(\.threads-comments, \.game-chat\) \{[^}]*grid-template-rows:/m, css)
    assert_no_match(/(?<!max-)height: 70dvh;|min-height: 24rem;/, rules)
    assert_no_match(/\[data-picks-side(?:[^\{]*)\{[^}]*overflow(?:-y)?:/m, css)
  end

  test "mobile Threads bounds the page and scrolls messages inside the rounded panel above its composer" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    mobile = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)

    assert mobile, "Expected mobile-only Threads rules"
    assert_match(/body\.threads-layout \{[^}]*height: 100dvh;[^}]*overflow-y: auto;[^}]*display: flex;[^}]*flex-direction: column;/m, mobile[1])
    assert_match(/body\.threads-layout > main \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, mobile[1])
    assert_match(/body\.threads-layout section\.threads-comments \{[^}]*flex: 1 1 auto;[^}]*display: flex;[^}]*flex-direction: column;[^}]*overflow: visible;/m, mobile[1])
    assert_match(/body\.threads-layout section\.threads-comments \.threads-composer \{[^}]*flex: none;/m, mobile[1])
    assert_no_match(/section\.threads-comments \{[^}]*margin-bottom: calc\(11rem/m, mobile[1])
    assert_no_match(/section\.threads-comments \.threads-composer \{[^}]*position: fixed;/m, mobile[1])
    assert_no_match(/margin-bottom:/, mobile[1].match(/section:is\(\.threads-comments, \.game-chat\) \{([^}]*)\}/)[1])
    assert_match(/body:is\(\.threads-layout, \.game-show-layout\) > main \{\s*padding-bottom: max\(0\.75rem, env\(safe-area-inset-bottom, 0px\)\);\s*\}/, mobile[1])
    assert_no_match(/flex-direction:\s*column-reverse/, css)
  end

  test "mobile game show keeps the hero and composer reachable with an internally scrolling feed at all heights" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    mobile = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)[1]

    assert_match(/body\.game-show-layout \{[^}]*height: 100dvh;[^}]*overflow-y: auto;[^}]*display: flex;[^}]*flex-direction: column;/m, mobile)
    assert_match(/body\.game-show-layout > header \{[^}]*flex: none;/m, mobile)
    assert_match(/body\.game-show-layout > main \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*overflow: visible;[^}]*display: flex;[^}]*flex-direction: column;/m, mobile)
    assert_match(/body\.game-show-layout \[data-picks-layout\] \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;[^}]*align-items: stretch;/m, mobile)
    assert_match(/body\.game-show-layout \[data-game-content\] \{[^}]*flex: 1;[^}]*min-height: 0;[^}]*display: flex;[^}]*flex-direction: column;/m, mobile)
    assert_match(/body\.game-show-layout \[data-game-content\] > section\[id\^="game_hero_"\] \{[^}]*flex: none;/m, mobile)
    panel = mobile.match(/body\.game-show-layout section\.game-chat \{([^}]*)\}/)[1]
    assert_match(/flex: 1 1 auto;[^}]*display: flex;[^}]*flex-direction: column;[^}]*overflow: visible;/m, panel)
    assert_match(/section\.game-chat \.threads-composer \{[^}]*flex: none;/m, mobile)
    assert_match(/section\.game-chat \.threads-composer \{[^}]*order: 1;/m, mobile)
    assert_no_match(/@media \(max-width: 639px\) and \(max-height:/, css)
    assert_match(/:root\.threads-js body\.game-show-layout section\.game-chat \.threads-feed\[data-initial-scroll-pending\] \{[^}]*visibility: hidden;/m, css)
    assert_no_match(/body\.threads-layout/, Rails.root.join("app/views/games/show.html.erb").read)
    layout = Rails.root.join("app/views/layouts/application.html.erb").read
    assert_includes layout, "threads-layout' if controller_name == 'threads' && action_name == 'index'"
    assert_includes layout, "game-show-layout' if controller_name == 'games' && action_name == 'show'"
    comments = Rails.root.join("app/views/shared/_comments.html.erb").read
    assert_match(/class="mt-10 rounded-2xl border border-pine-600\/30 bg-white p-5 shadow-sm[^"]*<%= ' threads-comments' if local_assigns\[:threads\] %><%= ' game-chat' if local_assigns\[:game_chat\] %>"/, comments)
  end

  test "mobile game and Threads templates use one shared scrolling feed rule" do
    mobile = Rails.root.join("app/assets/stylesheets/application.css").read.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)[1]
    rule = ->(selector) { mobile.match(/#{Regexp.escape(selector)} \{([^}]*)\}/)[1].strip }

    assert_match(/flex: 1 1 0;[^}]*min-height: 12rem;[^}]*overflow-y: auto;[^}]*overflow-anchor: none;[^}]*overscroll-behavior: contain;[^}]*scrollbar-width: none;/m, rule.call(".threads-feed"))
    assert_match(/display: none;/, rule.call(".threads-feed::-webkit-scrollbar"))
    assert_equal 1, mobile.scan(/(?<![\w-])\.threads-feed \{/).size
    assert_equal 1, mobile.scan(/\.threads-feed::-webkit-scrollbar \{/).size
    assert_match(/'threads-feed' if local_assigns\[:chat\]/, Rails.root.join("app/views/shared/_comments_feed.html.erb").read)
    assert_match(/render "shared\/comments_feed"[^%]*chat: true/, Rails.root.join("app/views/shared/_comments.html.erb").read)
    assert_match(/render "shared\/comments"[^%]*threads: true/, Rails.root.join("app/views/threads/index.html.erb").read)
    assert_match(/render "shared\/comments"[^%]*game_chat: true/, Rails.root.join("app/views/games/show.html.erb").read)
  end

  test "mobile comment panels fit their feed floor and composer before scrolling the page" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    mobile = css.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)[1]
    panel = mobile.match(/section:is\(\.threads-comments, \.game-chat\) \{([^}]*)\}/)[1]
    feed = mobile.match(/\.threads-feed \{([^}]*)\}/)[1]

    assert_match(/min-height: min-content;/, panel)
    assert_match(/flex: 1 1 0;[^}]*min-height: 12rem;[^}]*overflow-y: auto;/m, feed)
    [ "body.threads-layout section.threads-comments", "body.game-show-layout section.game-chat" ].each do |selector|
      rule = mobile.match(/#{Regexp.escape(selector)} \{([^}]*)\}/)[1]
      assert_no_match(/min-height:\s*0;/, rule)
      assert_match(/flex: 1 1 auto;[^}]*display: flex;[^}]*flex-direction: column;[^}]*overflow: visible;/m, rule)
    end
    assert_match(/body\.threads-layout \{[^}]*overflow-y: auto;/m, mobile)
    assert_match(/body\.game-show-layout \{[^}]*overflow-y: auto;/m, mobile)
  end

  test "mobile game and Threads composers share spacing and lists share separator styling" do
    mobile = Rails.root.join("app/assets/stylesheets/application.css").read.match(/@media \(max-width: 639px\) \{(.*?)\n\}/m)[1]
    rule = ->(selector) { mobile.match(/#{Regexp.escape(selector)} \{([^}]*)\}/)[1].strip }

    %w[flex padding-top].each do |property|
      assert_equal rule.call("body.threads-layout section.threads-comments .threads-composer").match(/#{property}: ([^;]+);/)[1],
        rule.call("section.game-chat .threads-composer").match(/#{property}: ([^;]+);/)[1]
    end
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    assert_equal css.match(/section\.threads-comments \.threads-list \{([^}]*)\}/)[1],
      css.match(/section\.game-chat \.threads-list \{([^}]*)\}/)[1]
  end

  test "pending mobile page-one feed is hidden only with JS and reveals if modules fail" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read

    assert_match(/@media \(max-width: 639px\) \{\s*:root\.threads-js body\.threads-layout \.threads-feed\[data-initial-scroll-pending\] \{[^}]*visibility: hidden;[^}]*animation: threads-feed-fallback 0s 2s forwards;/m, css)
    assert_match(/:root\.threads-js body\.game-show-layout section\.game-chat \.threads-feed\[data-initial-scroll-pending\] \{[^}]*visibility: hidden;[^}]*animation: threads-feed-fallback 0s 2s forwards;/m, css)
    assert_match(/@keyframes threads-feed-fallback \{\s*to \{ visibility: visible; \}/, css)
  end

  test "Lexxy dark colors are confined to the comments section" do
    css = Rails.root.join("app/assets/stylesheets/application.css").read
    declarations = css.match(/:is\(:root\[data-theme="dark"\], :root\.dark\) section\[data-comments\] \{([^}]+)\}/)

    assert declarations, "Expected a comments-only dark theme rule"
    %w[canvas ink ink-medium ink-lighter ink-lightest ink-inverted accent-dark selected selected-hover code-token-comment code-token-property].each do |name|
      assert_match(/--lexxy-color-#{name}: #[0-9a-f]{6};/, declarations[1])
    end
    assert_includes declarations[1], "--lexxy-color-text: #f5f5f5;"
    assert_includes declarations[1], "--lexxy-color-text-subtle: #d4d4d4;"
  end
end
