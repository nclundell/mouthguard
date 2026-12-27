require "test_helper"

class MentionsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  def post(...)
    perform_enqueued_jobs(only: CommentMentionsJob) { super }
  end

  test "navbar subscribes only authenticated recipients to their own notification stream" do
    get root_path
    assert_select "header turbo-cable-stream-source", count: 0

    sign_in_as users(:one)
    get root_path
    signed = Turbo::StreamsChannel.signed_stream_name(CommentMention.notification_stream_for(users(:one)))
    assert_select "header turbo-cable-stream-source[signed-stream-name=?]", signed, count: 1

    sign_in_as users(:two)
    get root_path
    other_signed = Turbo::StreamsChannel.signed_stream_name(CommentMention.notification_stream_for(users(:two)))
    assert_select "header turbo-cable-stream-source[signed-stream-name=?]", other_signed, count: 1
    assert_select "header turbo-cable-stream-source[signed-stream-name=?]", signed, count: 0
  end

  test "suggestions require authentication and expose only safe fields" do
    get mention_users_path(q: "one"), as: :json
    assert_response :redirect
    get mention_users_path(q: ""), as: :json
    assert_response :redirect

    users(:one).update!(display_name: "Alice", first_name: "Caroline", last_name: "Smith")
    sign_in_as users(:two)
    [ "one", "ali", "caro", "smith" ].each do |query|
      get mention_users_path(q: query), as: :json
      assert_response :success
      assert_equal [ { "id" => users(:one).id, "handle" => users(:one).mention_handle, "name" => "Alice", "avatar_url" => nil } ], response.parsed_body
      assert_not_includes response.body, "one@example.com"
      assert_not_includes response.body, "password"
    end
    get mention_users_path(q: "notfound"), as: :json
    assert_equal [], response.parsed_body
  end

  test "a bare @ offers a bounded initial set without private fields" do
    11.times do |index|
      User.create!(email_address: "member#{index}@example.com", password: "password",
                   first_name: "Member", last_name: index.to_s, display_name: "Member #{index}")
    end
    sign_in_as users(:one)

    get mention_users_path(q: ""), as: :json

    assert_response :success
    assert_equal "all", response.parsed_body.first.fetch("id")
    assert_equal "here", response.parsed_body.second.fetch("id")
    assert_equal User.order(:id).limit(8).pluck(:id), response.parsed_body.drop(2).map { |user| user.fetch("id") }
    assert_equal %w[avatar_url handle id name], response.parsed_body.first.keys.sort
    assert_not_includes response.body, "example.com"
    assert_not_includes response.body, "password"
  end

  test "@all is offered for matching queries without exposing user details" do
    sign_in_as users(:one)
    get mention_users_path(q: "al"), as: :json
    assert_equal({ "id" => "all", "handle" => "all", "name" => "@all", "avatar_url" => nil },
      response.parsed_body.first)
    get mention_users_path(q: "alice"), as: :json
    assert response.parsed_body.none? { |entry| entry["id"] == "all" }
  end

  test "@here is offered for matching queries" do
    sign_in_as users(:one)
    get mention_users_path(q: "her"), as: :json
    assert_equal({ "id" => "here", "handle" => "here", "name" => "@here", "avatar_url" => nil },
      response.parsed_body.first)
    get mention_users_path(q: "hero"), as: :json
    assert response.parsed_body.none? { |entry| entry["id"] == "here" }
  end

  test "@all requires a complete literal token even when metadata is supplied" do
    sign_in_as users(:one)
    [ "Hello @alligator", "Hello @all@example.com", "Hello all" ].each do |body|
      post comments_path, params: { comment: {
        body: "<p>#{body}</p>", mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
      } }
      assert_empty Comment.last.comment_mentions
    end
    post comments_path, params: { comment: { body: "<p>@all</p>" } }
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
  end

  test "selected individual self mention never notifies the sender alongside @all" do
    sign_in_as users(:one)
    post comments_path, params: { comment: {
      body: "<p>@one <span data-comment-mention-id='all'>@all</span></p>", mention_user_ids: [ users(:one).id, "all" ], mention_occurrences: [ 0, 0 ]
    } }
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
  end

  test "suggestions use the same name as posted comments and include avatar URLs only when attached" do
    target = users(:one)
    target.update!(display_name: nil, first_name: "First", last_name: "Last")
    target.avatar.attach(fixture_file_upload("avatar.svg", "image/svg+xml"))
    sign_in_as users(:two)

    get mention_users_path(q: "first"), as: :json

    assert_response :success
    suggestion = response.parsed_body.sole
    assert_equal target.name, suggestion.fetch("name")
    assert_match %r{/rails/active_storage/blobs/}, suggestion.fetch("avatar_url")
    assert_equal target.mention_handle, suggestion.fetch("handle")

    target.avatar.purge
    get mention_users_path(q: "first"), as: :json
    assert_nil response.parsed_body.sole.fetch("avatar_url")
  end

  test "users without a display name use their full name in suggestions, selected mentions, and recovery" do
    target = users(:two)
    target.update!(display_name: nil)
    sign_in_as users(:one)

    get mention_users_path(q: "two"), as: :json
    assert_response :success
    assert_equal({ "id" => target.id, "handle" => "two", "name" => "Player Account", "avatar_url" => nil },
      response.parsed_body.sole)

    post comments_path, params: { comment: {
      body: "<p>@two @two</p>", mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
    } }
    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target ], comment.mentioned_users.to_a
    get threads_path
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal "@two Player Account", fragment.text.strip
    assert_equal [ "Player Account" ], fragment.css("strong.font-semibold").map(&:text)

    post comments_path, params: { comment: {
      body: "<p>@two @two</p><img src='https://example.com/invalid.png'>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
    } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: target.id, handle: "two", name: "Player Account", occurrence: 1 } ].to_json
  end

  test "duplicate handles retain distinct selected identities and do not leak email" do
    duplicate = User.create!(email_address: "one@different.test", password: "password", first_name: "Other", last_name: "One", display_name: "Other One")
    sign_in_as users(:two)
    get mention_users_path(q: "one"), as: :json
    assert_equal [ users(:one).id, duplicate.id ], response.parsed_body.map { |entry| entry.fetch("id") }
    assert_equal [ users(:one).mention_handle, duplicate.mention_handle ], response.parsed_body.map { |entry| entry.fetch("handle") }
    assert_equal "one", duplicate.mention_handle
    assert_equal "Other One", response.parsed_body.last.fetch("name")
    assert_not_includes response.body, "different.test"
  end

  test "composer offers mentions on both Threads and game" do
    sign_in_as users(:one)
    get threads_path
    assert_select "lexxy-editor.comment-composer[data-mention-url=?]", mention_users_path
    game = Game.create!(cfbd_id: 99_902, start: 1.day.from_now)
    get game_path(game)
    assert_select "lexxy-editor.comment-composer[data-mention-url=?]", mention_users_path
  end

  test "selected user ID is saved and its name displays in the posted text" do
    sign_in_as users(:one)
    target = users(:two)
    post comments_path, params: { comment: { body: "<p>Hi @#{target.mention_handle}!</p>", mention_user_ids: [ target.id ] } }
    assert_equal [ target ], Comment.last.mentioned_users.to_a
    get threads_path
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{Comment.last.id} .lexxy-content")
    assert_equal "Hi #{target.mention_name}!", fragment.text.strip
    assert_equal [ target.mention_name ], fragment.css("strong.font-semibold").map(&:text)
    assert_not_includes fragment.text, target.email_address
    assert_select "li#comment_#{Comment.last.id} .lexxy-content", text: /@#{target.mention_handle}/, count: 0
    mention = Comment.last.comment_mentions.sole
    assert_nil mention.read_at
    assert_nil mention.dismissed_at

    now = Time.current
    mention.update!(read_at: now, dismissed_at: now)
    assert_equal [ mention ], CommentMention.where(read_at: now, dismissed_at: now).to_a

    post comments_path, params: { comment: { body: "<p>Hi again</p>", mention_user_ids: [ target.id ] } }
    assert_empty Comment.last.mentioned_users

    post comments_path, params: { comment: { body: "<p>@#{target.mention_handle}fold</p>", mention_user_ids: [ target.id ] } }
    assert_empty Comment.last.mentioned_users
  end

  test "selected tokens split across markup stay literal and do not notify" do
    sign_in_as users(:one)
    target = users(:two)

    [ [ "<p>@<em>two</em></p>", target.id ],
      [ "<p><span data-comment-mention-id='#{target.id}'>@<em>two</em></span></p>", target.id ],
      [ "<p><span data-comment-mention-id='here'>@<em>here</em></span></p>", "here" ] ].each do |body, id|
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: {
          body: body, mention_user_ids: [ id ], mention_occurrences: [ 0 ]
        } }
      end

      assert_redirected_to threads_path
      comment = Comment.last
      assert_empty comment.comment_mentions
      saved = Nokogiri::HTML.fragment(comment.body.body.to_html)
      assert_equal "@#{id == target.id ? 'two' : id}", saved.text.strip
      assert_equal id == target.id ? "two" : id, saved.at_css("em").text
      assert_empty saved.css("[data-comment-mention-id]")
      assert_empty saved.css("strong.font-semibold")
    end
  end

  test "a split token does not prevent a later complete selected mention" do
    sign_in_as users(:one)
    target = users(:two)

    post comments_path, params: { comment: {
      body: "<p>@<em>two</em> @two</p>",
      mention_user_ids: [ target.id, target.id ], mention_occurrences: [ 0, 1 ]
    } }

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target.id ], comment.comment_mentions.pluck(:user_id)
    saved = Nokogiri::HTML.fragment(comment.body.body.to_html)
    assert_equal "two", saved.at_css("em").text
    assert_equal [ target.mention_name ], saved.css("strong.font-semibold").map(&:text)
    assert_equal "@two #{target.mention_name}", saved.text.strip
  end

  test "a split token does not steal a later renderable selection of the same handle" do
    target = users(:two)
    sign_in_as users(:one)

    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: {
        body: "<p>@<em>two</em> <span data-comment-mention-id='#{target.id}'>@two</span></p>",
        mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
      } }
    end

    comment = Comment.last
    assert_equal [ target.id ], comment.comment_mentions.pluck(:user_id)
    saved = Nokogiri::HTML.fragment(comment.body.body.to_html)
    assert_equal "@two #{target.mention_name}", saved.text.strip
    assert_equal [ target.mention_name ], saved.css("strong.font-semibold").map(&:text)
    assert_equal "two", saved.at_css("em").text
  end

  test "unmarked split individual mention without occurrence metadata stays literal" do
    sign_in_as users(:one)
    target = users(:two)

    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      post comments_path, params: { comment: {
        body: "<p>@<em>two</em></p>", mention_user_ids: [ target.id ]
      } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_empty comment.comment_mentions
    assert_equal "<p>@<em>two</em></p>", Nokogiri::HTML.fragment(comment.body.body.to_html).at_css("p").to_html
  end

  test "@all notifies every registered user except the author once and stays literal" do
    third = User.create!(email_address: "third@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    sign_in_as users(:one)

    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='all'>@all</span> and @two and <span data-comment-mention-id='all'>@all</span></p>",
        mention_user_ids: [ "all", users(:two).id, "all" ], mention_occurrences: [ 0, 0, 1 ]
      } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ users(:two).id, third.id ].sort, comment.comment_mentions.pluck(:user_id).sort
    assert_equal 2, comment.comment_mentions.count
    assert comment.comment_mentions.all? { |mention| mention.read_at.nil? && mention.dismissed_at.nil? }
    get threads_path
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal "@all and #{users(:two).mention_name} and @all", fragment.text.strip
    assert_equal [ "@all", users(:two).mention_name, "@all" ], fragment.css("strong.font-semibold").map(&:text)
  end

  test "@all requires a complete token and does not notify on failed submissions" do
    sign_in_as users(:one)
    post comments_path, params: { comment: { body: "<p>@all</p>" } }
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)

    post comments_path, params: { comment: {
      body: "<p>mail@all@example.com @alliance @allfold</p>", mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
    } }
    assert_empty Comment.last.comment_mentions

    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      assert_no_difference "CommentMention.count" do
        post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='all'>@all</span></p><img src='https://example.com/invalid.png'>",
          mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
        } },
          as: :turbo_stream
      end
    end
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: "all", handle: "all", name: "@all", occurrence: 0 } ].to_json
  end

  test "literal @all notifies without selection but ignores addresses, larger words, and code" do
    sign_in_as users(:one)
    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: { body: "<p>Hello @all!</p>" } }
    end
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    assert_equal "Hello @all!", Comment.last.body.to_plain_text.strip

    [ "<p>mail@all.example @alliance</p>",
      "<p>@all@example.com</p>",
      "<p><code>@all</code> <a href='https://example.com'>@all</a></p>" ].each do |body|
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: { body: body, mention_user_ids: [ "all" ], mention_occurrences: [ 0 ] } }
      end
      assert_empty Comment.last.comment_mentions
    end
  end

  test "unmarked formatted @all notifies all users except the author" do
    third = User.create!(email_address: "third-formatted@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    sign_in_as users(:one)

    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: { body: '<p><span class="font-semibold">@all</span></p>' } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ users(:two).id, third.id ].sort, comment.comment_mentions.pluck(:user_id).sort
    assert_equal "@all", Nokogiri::HTML.fragment(comment.body.body.to_html).text.strip
  end

  test "literal @all checks boundaries across inline markup without crossing paragraphs or excluded content" do
    sign_in_as users(:one)

    [ "<p>@all<em>iance</em></p>",
      "<p><span data-comment-mention-id='all'>@all</span><em>iance</em></p>",
      "<p>@<em>alliance</em></p>",
      "<p>mail@<em>all</em></p>",
      "<p>@<a href='https://example.com'>all</a></p>",
      "<p>@all<a href='https://example.com'>iance</a></p>",
      "<p><a href='https://example.com'>@</a>all</p>",
      "<p>@<code>all</code></p>",
      "<p>@<pre>all</pre></p>",
      "<p>@<script>all</script></p>",
      "<p>@<style>all</style></p>" ].each do |body|
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: { body: body, mention_user_ids: [ "all" ], mention_occurrences: [ 0 ] } }
      end
      assert_redirected_to threads_path
      assert_empty Comment.last.comment_mentions
    end

    [ "<p>@<em>all</em></p>",
      "<p>@<code>all</code> @all</p>",
      "<p>@all<a href='https://example.com'> link</a></p>",
      "<p>@all</p><p>iance</p>" ].each do |body|
      assert_performed_jobs 1, only: CommentMentionsJob do
        post comments_path, params: { comment: { body: body } }
      end
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    end
  end

  test "a typed @all still notifies with unrelated individual mention metadata" do
    sign_in_as users(:one)
    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: {
        body: "<p>@all and @two</p>", mention_user_ids: [ users(:two).id ], mention_occurrences: [ 0 ]
      } }
    end
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
  end

  test "split @all marker is literal unless a separate valid marker is selected" do
    sign_in_as users(:one)
    [ {}, { mention_user_ids: [ "all" ], mention_occurrences: [ 0 ] } ].each do |selection|
      assert_performed_jobs 1, only: CommentMentionsJob do
        post comments_path, params: { comment: {
          body: "<p><span data-comment-mention-id='all'>@<em>all</em></span></p>",
          **selection
        } }
      end
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    end
    assert_empty Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold")

    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='all'>@<em>all</em></span> <span data-comment-mention-id='all'>@all</span></p>",
        mention_user_ids: [ "all" ], mention_occurrences: [ 1 ]
      } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)
    saved = Nokogiri::HTML.fragment(comment.body.body.to_html)
    assert_equal "@all @all", saved.text.strip
    assert_equal [ "@all" ], saved.css("strong.font-semibold").map(&:text)
    assert_empty saved.css("[data-comment-mention-id]")
  end

  test "malformed @all marker does not suppress a separate literal token" do
    sign_in_as users(:one)

    [ "<p><span data-comment-mention-id='all'>@<em>all</em></span> @all</p>",
      "<p><span data-comment-mention-id='all'>not a mention</span> @all</p>",
      "<p><span data-comment-mention-id='all'>@all</span> @all</p>",
      "<p><span data-comment-mention-id='here'>@all</span> @all</p>" ].each do |body|
      assert_performed_jobs 1, only: CommentMentionsJob do
        post comments_path, params: { comment: { body: body } }
      end
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    end
  end

  test "selected markers inside links and code do not notify" do
    Comment.create!(user: users(:two), body: "Earlier Threads")
    sign_in_as users(:one)

    [ [ "all", "@all" ], [ "here", "@here" ], [ users(:two).id, "@two" ] ].each do |id, token|
      [ "<a href='https://example.com'>", "<code>" ].each do |opening|
        closing = opening.start_with?("<a") ? "</a>" : "</code>"
        assert_no_enqueued_jobs(only: CommentMentionsJob) do
          post comments_path, params: { comment: {
            body: "<p>#{opening}<span data-comment-mention-id='#{id}'>#{token}</span>#{closing}</p>",
            mention_user_ids: [ id ], mention_occurrences: [ 0 ]
          } }
        end
        assert_empty Comment.last.comment_mentions
        assert_empty Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold")
      end
    end
  end

  test "a standalone @all split by a malformed marker notifies as literal text" do
    sign_in_as users(:one)

    [ {}, { mention_user_ids: [ "all" ], mention_occurrences: [ 0 ] } ].each do |selection|
      assert_performed_jobs 1, only: CommentMentionsJob do
        post comments_path, params: { comment: {
          body: "<p>@<span data-comment-mention-id='all'>all</span></p>", **selection
        } }
      end
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
      assert_empty Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold")
    end
  end

  test "an inline suffix prevents a split malformed @all marker from notifying" do
    sign_in_as users(:one)

    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      post comments_path, params: { comment: {
        body: "<p>@<span data-comment-mention-id='all'>all</span><em>iance</em></p>",
        mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
      } }
    end
    assert_empty Comment.last.comment_mentions
  end

  test "selected @all inside excluded elements does not notify" do
    sign_in_as users(:one)

    [ "<a href='https://example.com'>", "<code>", "<pre>", "<script>", "<style>" ].each do |opening|
      closing = "</#{opening[/\A<(\w+)/, 1]}>"
      body = "<p>#{opening}<span data-comment-mention-id='all'>@all</span>#{closing}</p>"
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: {
          body: body, mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
        } }
      end
      assert_empty Comment.last.comment_mentions
      assert_empty Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold")
    end
  end

  test "invalid @all occurrence metadata does not suppress an unmarked literal token" do
    sign_in_as users(:one)

    [ "<p>@all</p>",
      "<p><span data-comment-mention-id='all'>@<em>all</em></span> @all</p>",
      "<p><span data-comment-mention-id='all'>@all</span> @all</p>" ].each do |body|
      assert_performed_jobs 1, only: CommentMentionsJob do
        post comments_path, params: { comment: {
          body: body, mention_user_ids: [ "all" ], mention_occurrences: [ "invalid" ]
        } }
      end
      assert_redirected_to threads_path
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    end
  end

  test "an unselected or invalid selected @all marker does not notify by itself" do
    sign_in_as users(:one)

    [ {}, { mention_user_ids: [ "all" ], mention_occurrences: [ "invalid" ] },
      { mention_user_ids: [ "all" ], mention_occurrences: [ 1 ] } ].each do |selection|
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: {
          body: "<p><span data-comment-mention-id='all'>@all</span></p>", **selection
        } }
      end
      assert_empty Comment.last.comment_mentions
    end
  end

  test "valid selected @all marker notifies alongside a separate literal token" do
    sign_in_as users(:one)

    assert_performed_jobs 1, only: CommentMentionsJob do
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='all'>@all</span> and @all</p>",
        mention_user_ids: [ "all" ], mention_occurrences: [ 0 ]
      } }
    end

    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    saved = Nokogiri::HTML.fragment(Comment.last.body.body.to_html)
    assert_equal [ "@all" ], saved.css("strong.font-semibold").map(&:text)
    assert_equal "@all and @all", saved.text.strip
  end

  test "selected user named all notifies only that user unless a separate literal @all appears" do
    target = User.create!(email_address: "all@example.com", password: "password",
      first_name: "All", last_name: "Player")
    third = User.create!(email_address: "third-all@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>@all</span></p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 0 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ target.id ], Comment.last.comment_mentions.pluck(:user_id)
    assert_not_includes Comment.last.comment_mentions.pluck(:user_id), third.id

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>@all</span> and @all</p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 0 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ users(:two).id, target.id, third.id ].sort, Comment.last.comment_mentions.pluck(:user_id).sort
  end

  test "malformed numeric marker does not suppress a separate literal @all" do
    target = User.create!(email_address: "all@example.com", password: "password",
      first_name: "All", last_name: "Player")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>not a mention</span> @all</p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 0 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ users(:two).id, target.id ].sort, Comment.last.comment_mentions.pluck(:user_id).sort
  end

  test "@here notifies only earlier commenters in the same game and stays literal" do
    game = Game.create!(cfbd_id: 87_004, start: 1.day.from_now)
    other_game = Game.create!(cfbd_id: 87_005)
    Comment.create!(user: users(:two), game: other_game, body: "Other game")
    Comment.create!(user: users(:two), game: game, body: "Earlier game")
    sign_in_as users(:one)

    post game_comments_path(game), params: { comment: {
      body: "<p><span data-comment-mention-id='here'>@here</span> and @here</p>",
      mention_user_ids: [ "here" ], mention_occurrences: [ 0 ]
    } }

    assert_redirected_to game_path(game)
    comment = Comment.last
    assert_equal [ users(:two).id ], comment.comment_mentions.pluck(:user_id)
    get game_path(game)
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal "@here and @here", fragment.text.strip
    assert_equal [ "@here" ], fragment.css("strong.font-semibold").map(&:text)
  end

  test "@here on Threads includes current-season Threads commenters but not other chats or seasons" do
    game = Game.create!(cfbd_id: 87_006)
    third = User.create!(email_address: "third-here@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    old = Comment.create!(user: third, body: "Old Threads")
    old.update_column(:season, Current.season - 1)
    Comment.create!(user: third, game: game, body: "Other chat")
    Comment.create!(user: users(:two), body: "Current Threads")
    Comment.create!(user: users(:one), body: "Author's earlier post")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='here'>@here</span> @two</p>",
      mention_user_ids: [ "here", users(:two).id ], mention_occurrences: [ 0, 0 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    assert_equal "@here #{users(:two).mention_name}", Comment.last.body.to_plain_text.strip
  end

  test "@all, @here, and an individual mention notify the union once without the sender" do
    third = User.create!(email_address: "third-combined@example.com", password: "password",
      first_name: "Third", last_name: "Player")
    fourth = User.create!(email_address: "fourth-combined@example.com", password: "password",
      first_name: "Fourth", last_name: "Player")
    Comment.create!(user: users(:two), body: "Earlier Threads")
    Comment.create!(user: users(:one), body: "Sender's earlier post")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='all'>@all</span> " \
        "<span data-comment-mention-id='here'>@here</span> @two</p>",
      mention_user_ids: [ "all", "here", users(:two).id ], mention_occurrences: [ 0, 0, 0 ]
    } }

    assert_redirected_to threads_path
    recipients = Comment.last.comment_mentions.pluck(:user_id)
    assert_equal [ users(:two).id, third.id, fourth.id ].sort, recipients.sort
    assert_equal recipients.uniq.size, recipients.size
  end

  test "@here requires selected identity and does not notify on failed submissions" do
    Comment.create!(user: users(:two), body: "Earlier Threads")
    sign_in_as users(:one)
    post comments_path, params: { comment: { body: "<p>@here</p>", mention_user_ids: [ "here" ], mention_occurrences: [ 0 ] } }
    assert_empty Comment.last.comment_mentions

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='here'>@herefold</span></p>",
      mention_user_ids: [ "here" ], mention_occurrences: [ 0 ]
    } }
    assert_empty Comment.last.comment_mentions

    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='here'>@here</span></p><img src='https://example.com/invalid.png'>",
        mention_user_ids: [ "here" ], mention_occurrences: [ 0 ]
      } }, as: :turbo_stream
    end
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: "here", handle: "here", name: "@here", occurrence: 0 } ].to_json
  end

  test "an individually selected self mention does not notify the sender alongside @all" do
    sign_in_as users(:one)
    [ [ "all", users(:one).id ], [ users(:one).id, "all" ] ].each do |ids|
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='all'>@all</span> @one</p>", mention_user_ids: ids, mention_occurrences: [ 0, 0 ]
      } }
      assert_redirected_to threads_path
      assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    end
  end

  test "missing comment body follows normal validation even with selected mentions" do
    sign_in_as users(:one)

    assert_no_difference "Comment.count" do
      post comments_path, params: { comment: { mention_user_ids: [ users(:two).id ] } }, as: :turbo_stream
    end

    assert_response :unprocessable_entity
    assert_select "turbo-stream template #comment-errors[role=alert]", text: /Body can't be blank/
  end

  test "oversized occurrence metadata does not alter selected mention positions" do
    first = users(:two)
    second = User.create!(email_address: "two@other.test", password: "password", first_name: "Second", last_name: "Two", display_name: "Second Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two @two</p>",
      mention_user_ids: [ first.id, second.id ],
      mention_occurrences: [ 0, 1 ] + Array.new(2_000, "not-an-occurrence")
    } }

    assert_redirected_to threads_path
    assert_equal [ first, second ].sort_by(&:id), Comment.last.mentioned_users.sort_by(&:id)
    assert_equal "#{first.mention_name} #{second.mention_name}",
      Nokogiri::HTML.fragment(Comment.last.body.body.to_html).text.strip
  end

  test "invalid selected ID does not shift a later selected occurrence" do
    target = users(:two)
    target.update!(display_name: "Selected Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two @two</p>",
      mention_user_ids: [ "invalid", target.id ], mention_occurrences: [ 0, 1 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ target ], Comment.last.mentioned_users.to_a
    assert_equal "@two Selected Two", Comment.last.body.to_plain_text.strip
    assert_equal [ "Selected Two" ], Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold").map(&:text)
    assert_equal "@two ", Nokogiri::HTML.fragment(Comment.last.body.body.to_html).at_css("p").children.first.text
  end

  test "selected IDs and occurrences stay aligned when invalid IDs precede them" do
    target = users(:two)
    target.update!(display_name: "Selected Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two @two @one</p>",
      mention_user_ids: Array.new(49, "invalid") + [ target.id, users(:one).id ],
      mention_occurrences: Array.new(49, 0) + [ 1, 0 ]
    } }

    assert_redirected_to threads_path
    assert_equal [ target ], Comment.last.mentioned_users.to_a
    assert_equal "@two Selected Two #{users(:one).mention_name}", Comment.last.body.to_plain_text.strip
  end

  test "special selections after 50 individual IDs retain their matching occurrences" do
    Comment.create!(user: users(:two), body: "Earlier Threads")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='all'>@all</span> " \
        "<span data-comment-mention-id='here'>@here</span></p>",
      mention_user_ids: Array.new(50, users(:one).id) + [ "all", "here" ],
      mention_occurrences: Array.new(52, 0)
    } }

    assert_redirected_to threads_path
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    assert_equal [ "@all", "@here" ],
      Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold").map(&:text)
  end

  test "special selections after the old metadata cutoff retain their matching occurrences" do
    Comment.create!(user: users(:two), body: "Earlier Threads")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='all'>@all</span> " \
        "<span data-comment-mention-id='here'>@here</span></p>",
      mention_user_ids: Array.new(110, users(:one).id) + [ "all", "here" ],
      mention_occurrences: Array.new(112, 0)
    } }

    assert_redirected_to threads_path
    assert_equal [ users(:two).id ], Comment.last.comment_mentions.pluck(:user_id)
    assert_equal [ "@all", "@here" ],
      Nokogiri::HTML.fragment(Comment.last.body.body.to_html).css("strong.font-semibold").map(&:text)
  end

  test "an intact numeric @all marker without selected metadata never becomes a global mention" do
    target = User.create!(email_address: "all@example.com", password: "password",
      first_name: "All", last_name: "Player")
    sign_in_as users(:one)

    [ {}, { mention_user_ids: Array.new(110, users(:one).id) + [ target.id ],
      mention_occurrences: Array.new(111, "invalid") } ].each do |selection|
      assert_no_enqueued_jobs(only: CommentMentionsJob) do
        post comments_path, params: { comment: {
          body: "<p><span data-comment-mention-id='#{target.id}'>@all</span></p>", **selection
        } }
      end
      assert_empty Comment.last.comment_mentions
    end
  end

  test "game comments retain selection by ID without adding links" do
    duplicate = User.create!(email_address: "two@other.test", password: "password", first_name: "Second", last_name: "Two", display_name: "Second Two")
    game = Game.create!(cfbd_id: 99_903, start: 1.day.from_now)
    sign_in_as users(:one)
    post game_comments_path(game), params: { comment: { body: "<p>Hello <span data-comment-mention-id='#{duplicate.id}'>@#{duplicate.mention_handle}</span></p>", mention_user_ids: [ duplicate.id ] } }
    assert_equal [ duplicate ], Comment.last.mentioned_users.to_a
    assert_includes Comment.last.body.to_plain_text, duplicate.name
    get game_path(game)
    assert_select "li#comment_#{Comment.last.id} .lexxy-content", text: /Hello Second Two/
    assert_select "li#comment_#{Comment.last.id} .lexxy-content", text: /@two/, count: 0
    assert_select "li#comment_#{Comment.last.id}[data-comment-id=?]", Comment.last.id.to_s
    assert_select "li#comment_#{Comment.last.id} .lexxy-content a", count: 0
  end

  test "only selected markers display names; duplicate handles and plain typed handles stay distinct" do
    first = users(:two)
    first.update!(display_name: "First <Two>")
    second = User.create!(email_address: "two@other.test", password: "password", first_name: "Second", last_name: "Two", display_name: "Second Two")
    sign_in_as users(:one)
    post comments_path, params: { comment: {
      body: "<p>@two <span data-comment-mention-id='#{second.id}'>@two</span> <span data-comment-mention-id='#{first.id}'>@two</span></p>",
      mention_user_ids: [ second.id, first.id ], mention_occurrences: [ 1, 2 ]
    } }
    assert_equal [ first, second ].sort_by(&:id), Comment.last.mentioned_users.sort_by(&:id)
    get threads_path
    assert_select "li#comment_#{Comment.last.id} .lexxy-content", text: /@two Second Two First <Two>/
    assert_select "li#comment_#{Comment.last.id} .lexxy-content [data-comment-mention-id]", count: 0
    assert_select "li#comment_#{Comment.last.id} .lexxy-content script", count: 0
  end

  test "marked selection without occurrence metadata leaves an earlier raw handle untouched" do
    target = users(:two)
    target.update!(display_name: "Selected Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two <span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ]
    } }

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target ], comment.mentioned_users.to_a
    assert_equal "@two Selected Two", comment.body.to_plain_text.strip
    get threads_path
    assert_select "li#comment_#{comment.id} .lexxy-content", text: /@two Selected Two/
    assert_select "li#comment_#{comment.id} .lexxy-content [data-comment-mention-id]", count: 0
  end

  test "split marked user mention does not notify when its name cannot be rendered" do
    target = users(:two)
    sign_in_as users(:one)

    assert_no_enqueued_jobs(only: CommentMentionsJob) do
      post comments_path, params: { comment: {
        body: "<p><span data-comment-mention-id='#{target.id}'>@t<em>wo</em></span> @two</p>",
        mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
      } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_empty comment.comment_mentions
    assert_equal "@two @two", comment.body.to_plain_text.strip
    assert_empty Nokogiri::HTML.fragment(comment.body.body.to_html).css("strong.font-semibold")
  end

  test "malformed matching marker does not hide a valid same-user marker without metadata" do
    target = users(:two)
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>@t<em>wo</em></span> " \
        "<span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ]
    } }

    assert_equal [ target ], Comment.last.mentioned_users.to_a
    saved = Nokogiri::HTML.fragment(Comment.last.body.body.to_html)
    assert_equal "@two #{target.mention_name}", saved.text.strip
    assert_equal [ target.mention_name ], saved.css("strong.font-semibold").map(&:text)
  end

  test "invalid first identity cannot reserve an occurrence for a valid duplicate handle" do
    first = users(:two)
    second = User.create!(email_address: "two@other.test", password: "password",
      first_name: "Other", last_name: "Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{first.id}'>@t<em>wo</em></span> " \
        "<span data-comment-mention-id='#{second.id}'>@two</span></p>",
      mention_user_ids: [ first.id, second.id ], mention_occurrences: [ 1, 1 ]
    } }

    assert_equal [ second ], Comment.last.mentioned_users.to_a
    saved = Nokogiri::HTML.fragment(Comment.last.body.body.to_html)
    assert_equal "@two #{second.mention_name}", saved.text.strip
    assert_equal [ second.mention_name ], saved.css("strong.font-semibold").map(&:text)
  end

  test "multiple selected occurrences with one valid marker render only that marker" do
    target = users(:two)
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two <span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id, target.id ]
    } }

    assert_equal [ target ], Comment.last.mentioned_users.to_a
    saved = Nokogiri::HTML.fragment(Comment.last.body.body.to_html)
    assert_equal "@two #{target.mention_name}", saved.text.strip
    assert_equal [ target.mention_name ], saved.css("strong.font-semibold").map(&:text)
  end

  test "unrelated malformed same-user marker does not block an explicitly selected plain mention" do
    target = users(:two)
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>not a mention</span> @two</p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 0 ]
    } }

    assert_equal [ target ], Comment.last.mentioned_users.to_a
    saved = Nokogiri::HTML.fragment(Comment.last.body.body.to_html)
    assert_equal "not a mention #{target.mention_name}", saved.text.strip
    assert_empty saved.css("[data-comment-mention-id]")
  end

  test "unrelated malformed same-user marker does not block inferred valid selection" do
    target = users(:two)
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>not a mention</span> " \
        "<span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ]
    } }

    assert_equal [ target ], Comment.last.mentioned_users.to_a
    assert_equal "not a mention #{target.mention_name}", Comment.last.body.to_plain_text.strip
  end

  test "marked selection after a line break infers the second occurrence without metadata" do
    target = users(:two)
    target.update!(display_name: "Selected Two")
    sign_in_as users(:one)

    post comments_path, params: { comment: {
      body: "<p>@two<br><span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ]
    } }

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target ], comment.mentioned_users.to_a
    assert_equal 1, comment.body.to_plain_text.scan("@two").size
    assert_includes comment.body.to_plain_text, target.mention_name

    get threads_path
    assert_select "li#comment_#{comment.id} .lexxy-content" do
      assert_select "br", count: 1
      assert_select "[data-comment-mention-id]", count: 0
    end
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal "@two#{target.mention_name}", fragment.text.strip
  end

  test "missing occurrence metadata retains the marked position on validation failure" do
    target = users(:two)
    sign_in_as users(:one)
    post comments_path, params: { comment: {
      body: "<p>@two <span data-comment-mention-id='#{target.id}'>@two</span></p><img src='https://example.com/invalid.png'>",
      mention_user_ids: [ target.id ]
    } }, as: :turbo_stream

    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: target.id, handle: "two", name: target.mention_name, occurrence: 1 } ].to_json
  end

  test "ambiguous repeated markers without occurrence metadata do not select a guessed position" do
    target = users(:two)
    sign_in_as users(:one)
    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>@two</span> " \
        "<span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ]
    } }

    assert_redirected_to threads_path
    assert_empty Comment.last.mentioned_users
    assert_equal "@two @two", Comment.last.body.to_plain_text.strip
  end

  test "posted selected occurrence displays the selected name without relying on serialized marker spans" do
    target = users(:two)
    target.update!(display_name: "Second & <Two>")
    sign_in_as users(:one)
    streams = capture_turbo_stream_broadcasts("threads_comments") do
      post comments_path, params: { comment: {
        body: "<p>@two<br>@two</p><p>and @two</p>",
        mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
      } }
    end

    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target ], comment.mentioned_users.to_a
    assert_equal 2, comment.body.to_plain_text.scan("@two").size
    assert_includes comment.body.to_plain_text, target.mention_name
    saved = Nokogiri::HTML.fragment(comment.reload.body.body.to_html)
    assert_equal [ target.mention_name ], saved.css("strong.font-semibold").map(&:text)
    assert_equal 2, saved.text.scan("@two").size
    assert_equal 2, streams.size
    feed = streams.last.at_css("template #comments_feed")
    assert_includes feed.at_css("li#comment_#{comment.id}").text, target.mention_name
    assert_equal [ target.mention_name ], feed.css("li#comment_#{comment.id} .lexxy-content strong.font-semibold").map(&:text)
    get threads_path
    assert_select "li#comment_#{comment.id} .lexxy-content" do
      assert_select "br", count: 1
      assert_select "p", count: 2
      assert_select "span[data-comment-mention-id]", count: 0
      assert_select "strong.font-semibold", text: target.mention_name, count: 1
    end
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal 2, fragment.text.scan("@two").size
    assert_equal 2, fragment.xpath(".//text()[not(ancestor::strong)]").map(&:text).join.scan("@two").size
    assert_includes fragment.text, target.mention_name
    assert_not_includes fragment.to_html, "<Two>"
  end

  test "only the selected occurrence renders a name when repeated spans share an ID" do
    target = users(:two)
    sign_in_as users(:one)
    post comments_path, params: { comment: {
      body: "<p><span data-comment-mention-id='#{target.id}'>@two</span> " \
        "<span data-comment-mention-id='#{target.id}'>@two</span></p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 1 ]
    } }

    assert_equal [ target ], Comment.last.mentioned_users.to_a
    get threads_path
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{Comment.last.id} .lexxy-content")
    assert_equal "@two #{target.mention_name}", fragment.text.strip
    assert_select "li#comment_#{Comment.last.id} .lexxy-content [data-comment-mention-id]", count: 0
  end

  test "selected mentions after line and paragraph breaks render names rather than raw handles" do
    target = users(:two)
    sign_in_as users(:one)
    [ "<p>Hello<br><span data-comment-mention-id='#{target.id}'>@two</span></p>",
      "<p>Hello</p><p><span data-comment-mention-id='#{target.id}'>@two</span></p>" ].each do |body|
      post comments_path, params: { comment: {
        body: body, mention_user_ids: [ target.id ], mention_occurrences: [ 0 ]
      } }
      assert_redirected_to threads_path
      comment = Comment.last
      assert_equal [ target ], comment.mentioned_users.to_a
      get threads_path
      fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
      assert_includes fragment.text, target.mention_name
      assert_select "li#comment_#{comment.id} .lexxy-content", text: /@two/, count: 0
      assert_select "li#comment_#{comment.id} .lexxy-content [data-comment-mention-id]", count: 0
    end
  end

  test "removing one of two same-local-part mentions preserves only the surviving identity" do
    duplicate = User.create!(email_address: "two@other.test", password: "password", first_name: "Player", last_name: "Account")
    sign_in_as users(:one)
    survivor = users(:two)
    post comments_path, params: { comment: {
      body: "<p>Hello @#{survivor.mention_handle}</p>",
      mention_user_ids: [ survivor.id ]
    } }
    assert_equal [ survivor ], Comment.last.mentioned_users.to_a
    post comments_path, params: { comment: { body: "<p>Hello @two</p>", mention_user_ids: [ survivor.id, duplicate.id ] } }
    assert_empty Comment.last.mentioned_users
    post comments_path, params: { comment: { body: "<p>Hello @two</p>",
      mention_user_ids: [ survivor.id, duplicate.id ], mention_occurrences: [ 0, 0 ] } }
    assert_equal 1, Comment.last.mentioned_users.size
  end

  test "failed submission retains selected mention identities for retry" do
    sign_in_as users(:one)
    target = users(:two)
    body = "<p>Hello @#{target.mention_handle}</p><img src='https://example.com/invalid.png'>"
    post comments_path, params: { comment: { body: body, mention_user_ids: [ target.id ] } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: target.id, handle: target.mention_handle, name: target.mention_name, occurrence: 0 } ].to_json

    post comments_path, params: { comment: { body: "<p>Hello @two</p>",
      mention_user_ids: [ target.id ], mention_occurrences: [ 0 ] } }
    assert_redirected_to threads_path
    assert_equal [ target ], Comment.last.mentioned_users.to_a
  end

  test "failed post retains duplicate-handle occurrence identity and drops removed selections" do
    duplicate = User.create!(email_address: "two@other.test", password: "password", first_name: "Player", last_name: "Account")
    sign_in_as users(:one)
    body = "<p>@two and @two</p><img src='https://example.com/invalid.png'>"
    post comments_path, params: { comment: { body: body,
      mention_user_ids: [ users(:two).id, duplicate.id ], mention_occurrences: [ 0, 1 ] } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: users(:two).id, handle: "two", name: users(:two).mention_name, occurrence: 0 },
        { id: duplicate.id, handle: "two", name: duplicate.mention_name, occurrence: 1 } ].to_json

    post comments_path, params: { comment: { body: "<p>@two</p>",
      mention_user_ids: [ duplicate.id ], mention_occurrences: [ 0 ] } }
    assert_redirected_to threads_path
    assert_equal [ duplicate ], Comment.last.mentioned_users.to_a
  end

  test "failed post preserves repeated mentions of one user but saves one association" do
    sign_in_as users(:one)
    target = users(:two)
    body = "<p>Hello</p><p>@two and @two and @two</p><img src='https://example.com/invalid.png'>"
    post comments_path, params: { comment: { body: body,
      mention_user_ids: [ target.id, target.id ], mention_occurrences: [ 0, 1 ] } }, as: :turbo_stream
    assert_response :unprocessable_entity
    assert_select "turbo-stream template lexxy-editor[data-mention-recovery=?]",
      [ { id: target.id, handle: "two", name: target.mention_name, occurrence: 0 },
        { id: target.id, handle: "two", name: target.mention_name, occurrence: 1 } ].to_json

    post comments_path, params: { comment: { body: "<p>Hello</p><p>@two and @two and @two</p>",
      mention_user_ids: [ target.id, target.id ], mention_occurrences: [ 0, 1 ] } }
    assert_redirected_to threads_path
    comment = Comment.last
    assert_equal [ target ], comment.mentioned_users.to_a
    get threads_path
    fragment = Nokogiri::HTML(response.body).at_css("li#comment_#{comment.id} .lexxy-content")
    assert_equal [ target.mention_name, target.mention_name ], fragment.css("strong.font-semibold").map(&:text)
    assert_equal 1, fragment.xpath(".//text()[not(ancestor::strong)]").map(&:text).join.scan("@two").size
  end

  test "full email local parts remain searchable and visible" do
    unusual = User.create!(email_address: "o'hara@example.com", password: "password", first_name: "Player", last_name: "Account")
    sign_in_as users(:one)
    get mention_users_path(q: "o'hara"), as: :json
    assert_equal unusual.mention_handle, response.parsed_body.sole.fetch("handle")
    assert_equal "o'hara", unusual.mention_handle
    get mention_users_path(q: "o'hara"), as: :json
    assert_equal unusual.id, response.parsed_body.sole.fetch("id")
    assert_not_includes response.body, "example.com"
  end

  test "notifications and unread badge show only recipient's active mentions" do
    mine = notification_for(users(:one), body: "For one")
    other = notification_for(users(:two), body: "For two")
    read = notification_for(users(:one), body: "Already read")
    read.update!(read_at: Time.current)
    dismissed = notification_for(users(:one), body: "Dismissed")
    dismissed.update!(dismissed_at: Time.current)
    sign_in_as users(:one)

    get notifications_path

    assert_response :success
    assert_select "li#comment_mention_#{mine.id}", 1
    assert_select "li#comment_mention_#{read.id}", 1
    assert_select "li#comment_mention_#{other.id}", 0
    assert_select "li#comment_mention_#{dismissed.id}", 0
    assert_select "header summary[aria-label='Notifications, 1 unread'] > span[aria-hidden=true]", text: "1", count: 1
    assert_select "header li#bell_comment_mention_#{mine.id}", 1
    assert_select "header li#bell_comment_mention_#{read.id}", 1
    assert_select "header li#bell_comment_mention_#{other.id}", 0
    assert_select "header li#bell_comment_mention_#{dismissed.id}", 0
    assert_select "header li#bell_comment_mention_#{mine.id}[class*='hover:bg-neutral-800'][class*='focus-within:bg-neutral-800'] > form[action=?][method=post][class*='flex-1'] > button[class*='w-full'][class*='focus-visible:outline-2']", open_notification_path(mine), count: 1
    assert_select "header li#bell_comment_mention_#{mine.id} > a[class*='hover:bg-neutral-800']", count: 0
    assert_select "header li#bell_comment_mention_#{mine.id} form[action=?]", dismiss_notification_path(mine), count: 1
    assert_select "header li#bell_comment_mention_#{mine.id} form[action=?] input[name=source][value=menu]", dismiss_notification_path(mine), count: 1
    assert_select "header li#bell_comment_mention_#{mine.id} form[action=?] button[aria-label=?][title=?]",
      dismiss_notification_path(mine), "Dismiss notification from #{mine.comment.user.name}",
      "Dismiss notification from #{mine.comment.user.name}", count: 1
    assert_select "header li#bell_comment_mention_#{mine.id} form button[class*='hover:bg-neutral-800']", count: 0
    assert_select "header li#bell_comment_mention_#{mine.id} form[action=?] button svg[aria-hidden=true]",
      dismiss_notification_path(mine), count: 1
    assert_select "header li#bell_comment_mention_#{mine.id} form form", count: 0
    assert_select "main li#comment_mention_#{mine.id} form[action=?][method=post]", open_notification_path(mine), count: 1
    assert_select "header a[href=?]", notifications_path, text: "View all", count: 1
  end

  test "opening a mention immediately reads and dismisses only that notification before navigating" do
    threads_mention = notification_for(users(:one), body: "Thread mention")
    game = Game.create!(cfbd_id: 99_905)
    game_mention = notification_for(users(:one), body: "Game mention", game: game)
    other = threads_mention.comment.comment_mentions.create!(user: users(:two))
    sign_in_as users(:one)

    post open_notification_path(threads_mention)
    assert_redirected_to "#{threads_path(page: 1)}#comment_#{threads_mention.comment_id}"
    assert_not_nil threads_mention.reload.read_at
    assert_not_nil threads_mention.dismissed_at
    assert_nil game_mention.reload.read_at
    assert_nil game_mention.dismissed_at
    assert_nil other.reload.read_at
    assert_nil other.dismissed_at
    follow_redirect!
    assert_select "li#comment_#{threads_mention.comment_id}", 1
    assert_select "header summary[aria-label='Notifications, 1 unread'] > span[aria-hidden=true]", text: "1", count: 1
    assert_select "header li#bell_comment_mention_#{threads_mention.id}", count: 0
    assert_select "header li#bell_comment_mention_#{game_mention.id}", count: 1

    post open_notification_path(game_mention)
    assert_redirected_to "#{game_path(game, page: 1)}#comment_#{game_mention.comment_id}"
    assert_not_nil game_mention.reload.read_at
    assert_not_nil game_mention.dismissed_at
    get notifications_path
    assert_select "li#comment_mention_#{threads_mention.id}", 0
    assert_select "li#comment_mention_#{game_mention.id}", 0
    assert_select "header summary[aria-label='Notifications'] span[data-notifications-badge]", count: 0
    assert_nil other.reload.read_at
    assert_nil other.dismissed_at
  end

  test "opening an already read notification keeps its read time and dismisses it" do
    mention = notification_for(users(:one), body: "Previously read")
    mention.update!(read_at: 1.hour.ago)
    original_read_at = mention.reload.read_at
    sign_in_as users(:one)

    post open_notification_path(mention)

    assert_redirected_to "#{threads_path(page: 1)}#comment_#{mention.comment_id}"
    assert_equal original_read_at, mention.reload.read_at
    assert_not_nil mention.dismissed_at
  end

  test "visible comment endpoint reads only the signed-in recipient's active mentions" do
    mine = notification_for(users(:one), body: "Visible thread")
    other = mine.comment.comment_mentions.create!(user: users(:two))
    dismissed = notification_for(users(:one), body: "Dismissed")
    dismissed.update!(dismissed_at: Time.current)

    patch read_comment_mention_path(mine.comment)
    assert_redirected_to new_session_path
    assert_nil mine.reload.read_at

    sign_in_as users(:one)
    get threads_path
    assert_select "li#comment_#{mine.comment_id}[data-mention-read-url]", count: 0
    assert_select "section#comments[data-threads-order-unread-url-value=?]", unread_comment_mentions_path
    get unread_comment_mentions_path(comment_ids: [ mine.comment_id, dismissed.comment_id ])
    assert_equal [ mine.comment_id ], response.parsed_body
    patch read_comment_mention_path(mine.comment)
    assert_response :no_content
    assert_not_nil mine.reload.read_at
    assert_nil other.reload.read_at
    assert_nil dismissed.reload.read_at
    first_read_at = mine.read_at
    patch read_comment_mention_path(mine.comment)
    assert_response :no_content
    assert_equal first_read_at, mine.reload.read_at
    patch read_comment_mention_path(dismissed.comment)
    assert_response :no_content
    assert_nil dismissed.reload.read_at
    get unread_comment_mentions_path(comment_ids: [ mine.comment_id, dismissed.comment_id ])
    assert_equal [], response.parsed_body
    sign_in_as users(:two)
    get unread_comment_mentions_path(comment_ids: [ mine.comment_id, dismissed.comment_id ])
    assert_equal [ mine.comment_id ], response.parsed_body
    patch read_comment_mention_path(dismissed.comment)
    assert_nil dismissed.reload.read_at
  end

  test "nonrecipients cannot discover another user's unread comment ids" do
    mention = notification_for(users(:one), body: "For one")
    get unread_comment_mentions_path(comment_ids: [ mention.comment_id ])
    assert_redirected_to new_session_path

    sign_in_as users(:two)
    get unread_comment_mentions_path(comment_ids: [ mention.comment_id ])
    assert_equal [], response.parsed_body
    assert_nil mention.reload.read_at

    sign_in_as users(:one)
    get unread_comment_mentions_path(comment_ids: [ mention.comment_id ])
    assert_equal [ mention.comment_id ], response.parsed_body
    mention.update!(dismissed_at: Time.current)
    get unread_comment_mentions_path(comment_ids: [ mention.comment_id ])
    assert_equal [], response.parsed_body
  end

  test "shared live feed exposes no recipient state while new comments remain discoverable" do
    sign_in_as users(:one)
    streams = capture_turbo_stream_broadcasts("threads_comments") do
      Comment.create!(user: users(:two), body: "Live @one",
        comment_mentions: [ CommentMention.new(user: users(:one)) ])
    end
    comment = Comment.last
    feed = streams.sole.at_css("template #comments_feed")
    assert feed.at_css("li#comment_#{comment.id}[data-comment-id='#{comment.id}']")
    assert_nil feed.at_css("[data-mention-read-url]")
    assert_not_includes feed.to_html, "read_at"
    get unread_comment_mentions_path(comment_ids: [ comment.id ])
    assert_equal [ comment.id ], response.parsed_body
  end

  test "opening an older mention links to its paginated comment" do
    mention = notification_for(users(:one), body: "Older comment")
    25.times { |index| Comment.create!(user: users(:two), body: "Newer #{index}") }
    sign_in_as users(:one)

    post open_notification_path(mention)

    assert_redirected_to "#{threads_path(page: 2)}#comment_#{mention.comment_id}"
    assert_not_nil mention.reload.read_at
    assert_not_nil mention.dismissed_at
    follow_redirect!
    assert_select "li#comment_#{mention.comment_id}[data-comment-id=?]", mention.comment_id.to_s
  end

  test "archived season mentions remain visible and unread without a broken view action" do
    mention = notification_for(users(:one), body: "Archived mention")
    mention.comment.update_column(:season, Current.season - 1)
    sign_in_as users(:one)

    get notifications_path
    assert_select "li#comment_mention_#{mention.id}", text: /Archived season — comment unavailable/
    assert_select "form[action=?]", open_notification_path(mention), count: 0
    assert_select "main li#comment_mention_#{mention.id} form[action=?]", dismiss_notification_path(mention), count: 1
    assert_select "header summary[aria-label='Notifications, 1 unread'] > span[aria-hidden=true]", text: "1", count: 1
    assert_select "header li#bell_comment_mention_#{mention.id}", text: /Archived season — comment unavailable/
    assert_select "header li#bell_comment_mention_#{mention.id} form[action=?]", open_notification_path(mention), count: 0
    assert_select "header li#bell_comment_mention_#{mention.id} > div", text: /Archived season — comment unavailable/, count: 1
    assert_select "header li#bell_comment_mention_#{mention.id} form[action=?] button[aria-label=?]",
      dismiss_notification_path(mention), "Dismiss notification from #{mention.comment.user.name}", count: 1

    post open_notification_path(mention)
    assert_redirected_to notifications_path
    assert_nil mention.reload.read_at
    assert_nil mention.dismissed_at
    follow_redirect!
    assert_select "p[role=status]", text: /archived season/
    assert_select "li#comment_mention_#{mention.id}", 1
  end

  test "notification pages contain only scoped active mentions and bounded entries" do
    mine = Array.new(26) { |index| notification_for(users(:one), body: "Mine #{index}") }
    other = notification_for(users(:two), body: "Other")
    dismissed = notification_for(users(:one), body: "Dismissed")
    dismissed.update!(dismissed_at: Time.current)
    sign_in_as users(:one)

    get notifications_path
    assert_response :success
    assert_select "main ol > li", count: 25
    assert_select "li#comment_mention_#{mine.first.id}", count: 0
    assert_select "li#comment_mention_#{other.id}", count: 0
    assert_select "li#comment_mention_#{dismissed.id}", count: 0
    assert_select "nav[aria-label='Notification pages'] a[href=?]", notifications_path(page: 2), text: "Next"
    assert_select "nav[aria-label='Notification pages']", text: /Page 1 of 2/
    assert_select "header summary[aria-label='Notifications, 26 unread'] > span[aria-hidden=true]", text: "26", count: 1
    assert_select "header ol > li", count: 5
    assert_select "header li#bell_comment_mention_#{mine.first.id}", count: 0
    assert_select "header li#bell_comment_mention_#{mine.last.id}", count: 1

    get notifications_path(page: 2)
    assert_select "main ol > li", count: 1
    assert_select "li#comment_mention_#{mine.first.id}", count: 1
    assert_select "li#comment_mention_#{mine.last.id}", count: 0
    assert_select "nav[aria-label='Notification pages'] a[href=?]", notifications_path(page: 1), text: "Previous"
    assert_select "nav[aria-label='Notification pages'] a", text: "Next", count: 0
    assert_select "nav[aria-label='Notification pages']", text: /Page 2 of 2/

    get notifications_path(page: 999_999)
    assert_select "main ol > li", count: 1
    assert_select "nav[aria-label='Notification pages']", text: /Page 2 of 2/
  end

  test "malformed notification page parameters show the first page" do
    mentions = Array.new(26) { |index| notification_for(users(:one), body: "Mine #{index}") }
    sign_in_as users(:one)

    [ "#{notifications_path}?page[x]=1", notifications_path(page: [ 2 ]),
      notifications_path(page: "abc"), notifications_path(page: "0"),
      notifications_path(page: "-1") ].each do |path|
      get path
      assert_response :success
      assert_select "main ol > li", count: 25
      assert_select "li#comment_mention_#{mentions.first.id}", count: 0
      assert_select "li#comment_mention_#{mentions.last.id}", count: 1
      assert_select "nav[aria-label='Notification pages']", text: /Page 1 of 2/
    end
  end

  test "dismissal hides notifications and removes them from unread count" do
    mention = notification_for(users(:one), body: "Dismiss me")
    sign_in_as users(:one)

    patch dismiss_notification_path(mention)

    assert_redirected_to notifications_path
    assert_not_nil mention.reload.dismissed_at
    assert_nil mention.read_at
    get notifications_path
    assert_select "li#comment_mention_#{mention.id}", 0
    assert_select "header summary[aria-label='Notifications'] > span", count: 0
    post open_notification_path(mention)
    assert_response :not_found
  end

  test "menu dismissal replaces the open bell with current recipient notifications" do
    mention = notification_for(users(:one), body: "Dismiss from menu")
    remaining = notification_for(users(:one), body: "Keep in menu")
    other = notification_for(users(:two), body: "Other recipient")
    sign_in_as users(:one)

    patch dismiss_notification_path(mention), params: { source: "menu" }, as: :turbo_stream
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=replace][target=notifications_menu]", count: 1 do
      assert_select "template details#notifications_menu[open][data-unread-count='1']", count: 1
      assert_select "template details#notifications_menu summary[aria-label='Notifications, 1 unread']"
      assert_select "template li#bell_comment_mention_#{remaining.id}", count: 1
      assert_select "template li#bell_comment_mention_#{mention.id}", count: 0
      assert_select "template li#bell_comment_mention_#{other.id}", count: 0
    end
    assert_not_nil mention.reload.dismissed_at
    assert_nil remaining.reload.dismissed_at
    assert_nil other.reload.dismissed_at
  end

  test "menu dismissal removes its row when viewing the notifications inbox" do
    mention = notification_for(users(:one), body: "Dismiss from inbox menu")
    remaining = notification_for(users(:one), body: "Keep in inbox")
    sign_in_as users(:one)

    get notifications_path
    assert_select "main li#comment_mention_#{mention.id}", count: 1
    assert_select "header li#bell_comment_mention_#{mention.id}", count: 1

    patch dismiss_notification_path(mention), params: { source: "menu" },
      headers: { "HTTP_REFERER" => notifications_path }, as: :turbo_stream

    assert_response :success
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_select "turbo-stream[action=replace][target=notifications_menu]", count: 1 do
      assert_select "template details#notifications_menu[open]", count: 1
      assert_select "template li#bell_comment_mention_#{remaining.id}", count: 1
      assert_select "template li#bell_comment_mention_#{mention.id}", count: 0
    end
    assert_select "turbo-stream[action=remove][target=comment_mention_#{mention.id}]", count: 1
    assert_not_nil mention.reload.dismissed_at
  end

  test "menu dismissal keeps the bell open when the remaining notification is already read" do
    mention = notification_for(users(:one), body: "Dismiss unread notification")
    remaining = notification_for(users(:one), body: "Keep read notification")
    remaining.update!(read_at: Time.current)
    sign_in_as users(:one)

    patch dismiss_notification_path(mention), params: { source: "menu" }, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=notifications_menu]", count: 1 do
      assert_select "template details#notifications_menu[open][data-unread-count='0']", count: 1 do
        assert_select "summary[aria-label='Notifications'] span[data-notifications-badge]", count: 0
        assert_select "li#bell_comment_mention_#{remaining.id}", count: 1
        assert_select "li#bell_comment_mention_#{mention.id}", count: 0
      end
    end
    assert_not_nil mention.reload.dismissed_at
    assert_nil remaining.reload.dismissed_at
    assert_not_nil remaining.read_at
  end

  test "menu dismissal of the last active notification closes the bell" do
    mention = notification_for(users(:one), body: "Last notification")
    sign_in_as users(:one)

    patch dismiss_notification_path(mention), params: { source: "menu" }, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[action=replace][target=notifications_menu] template details#notifications_menu:not([open])[data-unread-count='0']", count: 1 do
      assert_select "summary[aria-label='Notifications'] span[data-notifications-badge]", count: 0
      assert_select "ol > li", count: 0
      assert_select "p", text: "No notifications yet."
    end
    assert_not_nil mention.reload.dismissed_at
  end

  test "inbox dismissal returns to its page and rejects external referrers" do
    mention = notification_for(users(:one), body: "Dismiss from inbox")
    sign_in_as users(:one)

    patch dismiss_notification_path(mention), headers: { "HTTP_REFERER" => threads_path }
    assert_redirected_to threads_path
    assert_not_nil mention.reload.dismissed_at
    assert_nil mention.read_at

    another = notification_for(users(:one), body: "Unsafe referrer")
    patch dismiss_notification_path(another), headers: { "HTTP_REFERER" => "https://outside.example/steal" }
    assert_redirected_to notifications_path
    assert_not_nil another.reload.dismissed_at
  end

  test "dismiss all changes only the current user's active notifications and updates the bell" do
    mine = notification_for(users(:one), body: "Unread")
    read = notification_for(users(:one), body: "Read")
    read_at = Time.current
    read.update!(read_at: read_at)
    read_at = read.reload.read_at
    already_dismissed = notification_for(users(:one), body: "Dismissed")
    previous_dismissal = 1.day.ago
    already_dismissed.update!(dismissed_at: previous_dismissal)
    previous_dismissal = already_dismissed.reload.dismissed_at
    other = notification_for(users(:two), body: "Other recipient")
    sign_in_as users(:one)

    get threads_path
    assert_select "header form[action=?]", dismiss_all_notifications_path, count: 1
    patch dismiss_all_notifications_path, headers: { "HTTP_REFERER" => threads_path }
    assert_redirected_to threads_path
    assert_not_nil mine.reload.dismissed_at
    assert_nil mine.read_at
    assert_not_nil read.reload.dismissed_at
    assert_equal read_at, read.read_at
    assert_equal previous_dismissal, already_dismissed.reload.dismissed_at
    assert_nil other.reload.dismissed_at
    assert_nil other.read_at
    follow_redirect!
    assert_select "header details#notifications_menu:not([open])", count: 1
    assert_select "header summary[aria-label='Notifications'] > span", count: 0
    assert_select "header ol > li", count: 0
    assert_select "header form[action=?]", dismiss_all_notifications_path, count: 0

    get notifications_path
    assert_select "main ol > li", count: 0
    assert_select "main form[action=?]", dismiss_all_notifications_path, count: 0
  end

  test "dismiss all from inbox returns to inbox, with fallback when referrer is unsafe or missing" do
    sign_in_as users(:one)
    mention = notification_for(users(:one), body: "Inbox")
    get notifications_path
    assert_select "main form[action=?]", dismiss_all_notifications_path, count: 1
    patch dismiss_all_notifications_path, headers: { "HTTP_REFERER" => notifications_path }
    assert_redirected_to notifications_path
    assert_not_nil mention.reload.dismissed_at

    another = notification_for(users(:one), body: "No referrer")
    patch dismiss_all_notifications_path
    assert_redirected_to notifications_path
    assert_not_nil another.reload.dismissed_at
    third = notification_for(users(:one), body: "External")
    patch dismiss_all_notifications_path, headers: { "HTTP_REFERER" => "https://outside.example/steal" }
    assert_redirected_to notifications_path
    assert_not_nil third.reload.dismissed_at
  end

  test "notifications require authentication and cannot be modified by another user" do
    mention = notification_for(users(:one), body: "Private mention")
    get notifications_path
    assert_redirected_to new_session_path
    post open_notification_path(mention)
    assert_redirected_to new_session_path
    patch dismiss_notification_path(mention)
    assert_redirected_to new_session_path
    patch dismiss_all_notifications_path
    assert_redirected_to new_session_path

    sign_in_as users(:two)
    get notifications_path
    assert_select "li#comment_mention_#{mention.id}", 0
    post open_notification_path(mention)
    assert_response :not_found
    patch dismiss_notification_path(mention)
    assert_response :not_found
    patch dismiss_notification_path(mention), params: { source: "menu" }, as: :turbo_stream
    assert_response :not_found
    patch dismiss_all_notifications_path
    assert_redirected_to notifications_path
    assert_nil mention.reload.read_at
    assert_nil mention.dismissed_at
  end

  private

  def notification_for(user, body:, game: nil)
    comment = Comment.create!(user: users(:two), game: game, body: body)
    comment.comment_mentions.create!(user: user)
  end
end
