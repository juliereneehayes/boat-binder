# Run in a fresh Ruby process from https_enforcement_test.rb. Only send in-memory
# Rack requests. Use synthetic configuration and no reachable database or services.
require "securerandom"

ENV.update(
  "RAILS_ENV" => "production", "RAILS_LOG_LEVEL" => "fatal",
  "SECRET_KEY_BASE" => SecureRandom.hex(64),
  "ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY" => SecureRandom.hex(32),
  "ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT" => SecureRandom.hex(32),
  "DATABASE_URL" => "postgresql://127.0.0.1:1/unused",
  "APP_HOST" => "app.example.test", "MAIL_FROM" => "test@example.test",
  "SMTP_ADDRESS" => "localhost", "SMTP_PORT" => "1", "SMTP_DOMAIN" => "example.test",
  "SMTP_USERNAME" => "unused", "SMTP_PASSWORD" => "unused",
  "AWS_EC2_METADATA_DISABLED" => "true", "AWS_REGION" => "us-west-2", "AWS_BUCKET" => "unused",
  "AWS_ACCESS_KEY_ID" => "unused", "AWS_SECRET_ACCESS_KEY" => "unused",
  "STRIPE_SECRET_KEY" => "unused", "STRIPE_WEBHOOK_SECRET" => "unused", "GOOGLE_ANALYTICS_MEASUREMENT_ID" => "G-TEST123"
)

require_relative "../../config/environment"
require "minitest/autorun"

class ProductionHttpsTest < Minitest::Test
  HTTP = { "HTTP_X_FORWARDED_PROTO" => "http", "HTTP_X_FORWARDED_PORT" => "80" }.freeze
  HTTPS = { "HTTP_X_FORWARDED_PROTO" => "https", "HTTP_X_FORWARDED_PORT" => "443" }.freeze

  def test_http_redirects_before_authentication_static_files_and_controllers
    %w[
      www.boat-binder.com/?utm_source=a%2Fb&tag=1&tag=2
      www.boat-binder.com/signup www.boat-binder.com/robots.txt www.boat-binder.com/sitemap.xml
      app.boat-binder.com/ app.boat-binder.com/session/new app.boat-binder.com/icon.png
      staging.boat-binder.com/marketing-preview staging.boat-binder.com/up
    ].each do |target|
      response = request(target, HTTP)
      assert_equal 301, response.status, target
      assert_equal "https://#{target}", response["location"]
      assert_nil response["set-cookie"]
      assert_empty response.body
      if target.start_with?("www.boat-binder.com/signup", "app.", "staging.")
        assert_equal "noindex", response["x-robots-tag"]
      else
        assert_nil response["x-robots-tag"]
      end
    end
  end

  def test_head_preserves_path_and_query
    target = "app.boat-binder.com/vessels/a%20b?tag=1&tag=2"
    response = request(target, HTTP, method: "HEAD")
    assert_equal 301, response.status
    assert_equal "https://#{target}", response["location"]
  end

  def test_ambiguous_forwarding_cannot_override_http_or_the_routed_host
    target = "app.boat-binder.com/session/new?source=demo"
    alternate = {
      "HTTP_FORWARDED" => "proto=https;host=other.example", "HTTP_X_FORWARDED_HOST" => "other.example",
      "HTTP_X_FORWARDED_SSL" => "on", "HTTP_X_FORWARDED_SCHEME" => "https", "rack.url_scheme" => "https"
    }
    [
      HTTP, HTTP.merge("HTTP_X_FORWARDED_PORT" => "8443"), {}, HTTPS.except("HTTP_X_FORWARDED_PROTO"),
      HTTPS.merge("HTTP_X_FORWARDED_PROTO" => "http, https"),
      HTTPS.merge("HTTP_X_FORWARDED_PORT" => "80")
    ].each do |headers|
      response = request(target, headers.merge(alternate)) do |req|
        assert_equal HTTP, req.env.slice(*HTTP.keys)
      end
      assert_equal 301, response.status
      assert_equal "https://#{target}", response["location"]
    end
  end

  def test_invalid_forwarded_ports_fall_back_to_http_and_redirect_to_standard_https
    target = "app.boat-binder.com/session/new?source=a%2Fb&tag=1&tag=2"
    [ nil, "", "invalid", "443, 80", "80, 443", "8443" ].each do |port|
      headers = HTTPS.merge("HTTP_X_FORWARDED_PORT" => port).compact
      response = request(target, headers) do |req|
        assert_equal HTTP, req.env.slice(*HTTP.keys), port.inspect
      end
      assert_equal 301, response.status
      assert_equal "https://#{target}", response["location"]
    end
  end

  def test_explicit_host_ports_do_not_change_the_https_redirect_port
    %w[80 443 8443].each do |port|
      response = request("www.boat-binder.com:#{port}/signup?source=a%2Fb", HTTP)
      assert_equal 301, response.status
      assert_equal "https://www.boat-binder.com/signup?source=a%2Fb", response["location"]
    end
  end

  def test_routed_https_keeps_hsts_cookies_and_marketing_identity
    headers = HTTPS.merge("HTTP_FORWARDED" => "proto=http", "HTTP_X_FORWARDED_HOST" => "app.boat-binder.com")
    response = request("www.boat-binder.com/?utm_source=test", headers) do |req|
      assert_equal HTTPS, req.env.slice(*HTTPS.keys)
      assert_equal "https://www.boat-binder.com", req.base_url
    end
    assert_equal 200, response.status
    assert_nil response["location"]
    assert_nil response["x-robots-tag"]
    assert_includes response.body, 'rel="canonical" href="https://www.boat-binder.com/"'
    assert_includes response.body, "G-TEST123"
    assert_equal "max-age=63072000; includeSubDomains", response["strict-transport-security"]
    cookies = Array(response["set-cookie"])
    assert cookies.any?
    assert cookies.all? { |cookie| cookie.match?(/; secure\b/i) }
  end

  def test_https_passes_through_on_app_and_staging
    %w[app.boat-binder.com/up staging.boat-binder.com/marketing-preview].each do |target|
      response = request(target, HTTPS) do |req|
        assert_equal "https://#{target.split("/").first}", req.base_url
      end
      assert_equal 200, response.status
      assert_equal "noindex", response["x-robots-tag"]
      refute_includes response.body, "G-TEST123"
    end
  end

  def test_bodyless_posts_redirect_only_on_http
    target = "app.boat-binder.com/webhooks/stripe"
    redirect = request(target, HTTP, method: "POST")
    assert_equal 308, redirect.status
    assert_equal "https://#{target}", redirect["location"]
    assert_equal 400, request(target, HTTPS, method: "POST").status # Missing signature
    assert_equal 422, request("app.boat-binder.com/session", HTTPS, method: "POST").status # Missing CSRF token
  end

  private

  def request(target, headers, method: "GET")
    # The router-to-dyno hop is HTTP even for an HTTPS visitor.
    env = Rack::MockRequest.env_for("http://#{target}", headers.merge("HTTP_HOST" => target.split("/").first, method:))
    response = Rack::MockResponse.new(*Rails.application.call(env))
    yield ActionDispatch::Request.new(env) if block_given?
    response
  end
end
