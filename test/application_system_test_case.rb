require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 375, 667 ]

  def after_teardown
    # Chrome 158 rejects Capybara's wildcard storage-clear command during reset.
    page.driver.quit
    super
  end
end
