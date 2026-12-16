require "test_helper"
# Signup chooses its rate-limit store at class load, before these tests simulate production.
require_relative "../../app/controllers/registrations_controller"

class SearchDiscoveryTest < ActionDispatch::IntegrationTest
  test "production sitemap lists exactly the reviewed anonymous canonical pages" do
    Rails.with(env: "production") do
      https!
      host! "www.boat-binder.com"
      get "/sitemap.xml?source=example"
      assert_response :ok
      assert_equal "application/xml", response.media_type

      xml = Nokogiri::XML(response.body) { |config| config.strict.nonet }
      ns = { "s" => "http://www.sitemaps.org/schemas/sitemap/0.9" }
      urls = xml.xpath("/s:urlset/s:url/s:loc", ns).map(&:text)
      assert_equal [ "https://www.boat-binder.com/" ], urls
      assert_empty xml.xpath("//s:lastmod", ns)

      urls.each do |url|
        get url
        assert_indexable_page(url)
      end
    end
  end

  test "both marketing homepages and www campaign visits declare the clean www canonical" do
    Rails.with(env: "production") do
      https!
      %w[boat-binder.com www.boat-binder.com].each do |host|
        host! host
        get "/"
        assert_indexable_page("https://www.boat-binder.com/")
      end

      host! "www.boat-binder.com"
      get "/", params: { utm_source: "newsletter", utm_campaign: "launch" }
      assert_indexable_page("https://www.boat-binder.com/")
    end
  end

  test "every marketing route except the staging preview has a registered canonical path" do
    Rails.application.routes.routes.each do |route|
      next unless route.defaults[:controller] == "marketing"
      next if route.name == "marketing_preview"

      action = route.defaults.fetch(:action)
      assert_empty route.required_parts, "Review dynamic marketing route #{route.path}"
      assert_equal PublicSite::PAGE_PATHS.fetch(action), route.format({})
    end
  end

  test "nonexistent marketing URLs return a non-indexable 404" do
    Rails.with(env: "production") do
      host! "www.boat-binder.com"
      get "/missing-marketing-page"
      assert_response :not_found
      assert_equal "noindex", response.headers["X-Robots-Tag"]
    end
  end

  test "production marketing robots files advertise the www sitemap and allow crawling" do
    Rails.with(env: "production") do
      %w[boat-binder.com www.boat-binder.com].each do |host|
        host! host
        get "/robots.txt"
        assert_response :ok
        assert_equal "text/plain", response.media_type
        assert_equal "User-agent: *\nDisallow:\nSitemap: https://www.boat-binder.com/sitemap.xml\n", response.body
      end
    end
  end

  test "Rails serves no sitemap on the apex marketing host" do
    Rails.with(env: "production") do
      host! "boat-binder.com"
      get "/sitemap.xml"
      assert_response :not_found
      assert_equal "noindex", response.headers["X-Robots-Tag"]
    end
  end

  test "staging application and unknown hosts expose no sitemap and return noindex" do
    Rails.with(env: "production") do
      %w[staging.boat-binder.com app.boat-binder.com example.test].each do |host|
        host! host
        assert_discovery_disabled
        get "/"
        assert_redirected_to new_session_path
        assert_equal "noindex", response.headers["X-Robots-Tag"]
      end

      host! "staging.boat-binder.com"
      get "/marketing-preview"
      assert_response :ok
      assert_select "link[rel=canonical]", count: 0
      assert_equal "noindex", response.headers["X-Robots-Tag"]
    end
  end

  test "development cannot enable discovery even on the production hostname" do
    Rails.with(env: "development") do
      host! "www.boat-binder.com"
      assert_discovery_disabled
      get "/"
      assert_response :ok
      assert_equal "noindex", response.headers["X-Robots-Tag"]
    end
  end

  test "transactional and protected pages are noindex even on the marketing host" do
    Rails.with(env: "production") do
      host! "www.boat-binder.com"
      [ signup_path, new_session_path ].each do |path|
        get path
        assert_response :ok
        assert_equal "noindex", response.headers["X-Robots-Tag"]
      end

      [ accounts_path, vessels_path, service_visits_path, admin_users_path ].each do |path|
        get path
        assert_redirected_to new_session_path
        assert_equal "noindex", response.headers["X-Robots-Tag"]
      end
    end
  end

  private

  def assert_indexable_page(url)
    assert_response :ok
    assert_equal "text/html", response.media_type
    assert_select "link[rel=canonical]", count: 1
    assert_select "link[rel=canonical][href=?]", url
    assert_nil response.headers["X-Robots-Tag"]
    assert_select "meta[name=robots], meta[name=googlebot]", count: 0
  end

  def assert_discovery_disabled
    get "/robots.txt"
    assert_response :ok
    assert_equal "User-agent: *\nDisallow:\n", response.body
    assert_equal "noindex", response.headers["X-Robots-Tag"]
    get "/sitemap.xml"
    assert_response :not_found
    assert_equal "noindex", response.headers["X-Robots-Tag"]
    get "/icon.png"
    assert_response :ok
    assert_equal "noindex", response.headers["X-Robots-Tag"]
  end
end
