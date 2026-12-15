require "test_helper"

class PublicSiteTest < ActiveSupport::TestCase
  test "errors on the marketing root get noindex while redirects and cache responses pass through" do
    Rails.with(env: "production") do
      [ 200, 301, 304, 404, 500 ].each do |status|
        headers = { "cache-control" => "private", "etag" => '"test"', "x-content-type-options" => "nosniff" }
        headers["location"] = "https://www.boat-binder.com/" if status == 301
        body = [ "response" ]
        middleware = PublicSite.new(->(_env) { [ status, headers.freeze, body ] })

        result = middleware.call(Rack::MockRequest.env_for("https://boat-binder.com/"))
        expected = status >= 400 ? headers.merge("x-robots-tag" => "noindex") : headers
        assert_equal [ status, expected, body ], result
      end
    end
  end
end
