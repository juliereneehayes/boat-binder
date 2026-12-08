require "application_system_test_case"

class BrowserStorageIsolationTest < ApplicationSystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1200, 900 ]

  test "browser reset clears cookies, local storage, and session storage" do
    visit root_path
    page.execute_script(<<~JAVASCRIPT)
      document.cookie = "boat_binder_storage_probe=present; path=/"
      localStorage.setItem("boat_binder_storage_probe", "present")
      sessionStorage.setItem("boat_binder_storage_probe", "present")
    JAVASCRIPT

    assert_includes page.evaluate_script("document.cookie"), "boat_binder_storage_probe=present"
    assert_equal "present", page.evaluate_script('localStorage.getItem("boat_binder_storage_probe")')
    assert_equal "present", page.evaluate_script('sessionStorage.getItem("boat_binder_storage_probe")')

    Capybara.reset_sessions!
    visit root_path

    assert_not_includes page.evaluate_script("document.cookie"), "boat_binder_storage_probe=present"
    assert_nil page.evaluate_script('localStorage.getItem("boat_binder_storage_probe")')
    assert_nil page.evaluate_script('sessionStorage.getItem("boat_binder_storage_probe")')
  end
end
