require "application_system_test_case"

class CommentAttachmentTest < ApplicationSystemTestCase
  test "an image attached to an empty Threads composer can be posted" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride",
      width: 1280, height: 800, deviceScaleFactor: 1, mobile: false)
    assert_equal 1280, evaluate_script("innerWidth")
    assert_equal 800, evaluate_script("innerHeight")

    visit new_session_path
    fill_in "Email address", with: users(:one).email_address
    fill_in "Password", with: "password"
    click_button "Sign in"
    assert_current_path root_path
    visit threads_path

    assert_selector "form.threads-composer lexxy-editor.comment-composer"
    assert_equal "", evaluate_script('document.querySelector("lexxy-editor.comment-composer").value')

    within "form.threads-composer" do
      attach_file "test/fixtures/files/picture.gif" do
        find("lexxy-editor button[data-command=uploadImage]").click
      end
      assert_selector "lexxy-editor figure img", wait: 10
      assert_selector "lexxy-editor.comment-composer", wait: 10 do |editor|
        editor.evaluate_script("this.value").include?("sgid=")
      end
    end
    assert_match(/action-text-attachment.*sgid=/, evaluate_script('document.querySelector("lexxy-editor.comment-composer").value'))

    click_button "Post comment"
    assert_current_path threads_path
    assert_selector "#comments_list > li .lexxy-content figure img[alt='picture.gif']"
    assert_equal "picture.gif", Comment.last.body.embeds.sole.filename.to_s
  end
end
