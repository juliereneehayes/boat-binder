require "test_helper"

# Remove this when a released Capybara version includes teamcapybara/capybara#2868.
# Capybara 3.40.0 uses "*" for Chrome storage cleanup; Chrome 158 rejects it.
if Gem.loaded_specs.fetch("capybara").version == Gem::Version.new("3.40.0")
  module Chrome158CapybaraStorageReset
    def reset!
      return super unless @browser

      origin = Addressable::URI.parse(current_url)&.origin
      origin = nil unless origin&.start_with?("http")
      super
    rescue Selenium::WebDriver::Error::InvalidArgumentError => error
      raise unless error.message.include?("invalid argument: * is not a valid URL")

      execute_cdp("Network.clearBrowserCookies")
      execute_cdp("Storage.clearDataForOrigin", origin:, storageTypes: "local_storage") if origin && clear_all_storage?
    end
  end

  Capybara::Selenium::Driver::ChromeDriver.prepend(Chrome158CapybaraStorageReset)
end

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :rack_test

  def sign_in_with_browser(user)
    visit new_session_path
    fill_in "Email", with: user.email_address
    fill_in "Password", with: TEST_PASSWORD
    click_button "Sign in"

    if page.has_current_path?(settings_mfa_enrollment_path)
      secret = user.reload.mfa_enrollment_secret
      fill_in "Verification code", with: ROTP::TOTP.new(
        secret,
        issuer: "Boat Binder",
        digits: 6,
        interval: 30
      ).now
      click_button "Confirm and enable MFA"
      assert_selector "ol li code", count: 10, wait: 10
      click_link "I saved my recovery codes"
    end

    assert_current_path root_path
  end
end
