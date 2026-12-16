require "test_helper"
require "open3"

class HttpsEnforcementTest < ActiveSupport::TestCase
  test "the production middleware stack enforces HTTPS behind the Heroku router" do
    # Changing Rails.env after boot would leave the test middleware stack in place.
    output, status = Open3.capture2e(RbConfig.ruby, Rails.root.join("test/configuration/production_https.rb").to_s)
    assert status.success?, output
  end
end
