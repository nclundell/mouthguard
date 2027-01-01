require "application_system_test_case"

class CommentUploadFeedbackTest < ApplicationSystemTestCase
  test "Threads and game chat show rejected file and upload failure feedback" do
    game = Game.create!(cfbd_id: 93_002, start: 1.day.from_now)

    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_current_path root_path

    [ threads_path, game_path(game) ].each do |path|
      visit path
      assert_selector "form.threads-composer lexxy-editor.comment-composer button[data-command=uploadImage]"
      assert_selector "form.threads-composer [data-comment-upload-feedback][role=alert].hidden", text: "", visible: :all

      execute_script(<<~JS)
        const editor = document.querySelector("form.threads-composer lexxy-editor.comment-composer");
        editor.addEventListener("lexxy:file-accept", (event) => event.preventDefault(), { once: true });
        editor.dispatchEvent(new CustomEvent("lexxy:file-accept", {
          bubbles: true, cancelable: true, detail: { file: new File([], "picture.svg", { type: "image/svg+xml" }) }
        }));
      JS
      assert_selector "form.threads-composer [data-comment-upload-feedback][role=alert]:not(.hidden)",
        text: "This file type isn't supported for comment attachments."

      execute_script(<<~JS)
        document.querySelector("form.threads-composer lexxy-editor.comment-composer").dispatchEvent(
          new CustomEvent("lexxy:file-accept", { bubbles: true, cancelable: true, detail: { file: new File([], "picture.gif", { type: "image/gif" }) } })
        );
      JS
      assert_selector "form.threads-composer [data-comment-upload-feedback].hidden", text: "", visible: :all

      execute_script(<<~JS)
        document.querySelector("form.threads-composer lexxy-editor.comment-composer button[data-command=uploadImage]").dispatchEvent(
          new CustomEvent("lexxy:upload-end", { bubbles: true, detail: { error: new Error("network failure") } })
        );
      JS
      assert_selector "form.threads-composer [data-comment-upload-feedback][role=alert]:not(.hidden)",
        text: "Image upload failed. Please try again."
    end
  end
end
