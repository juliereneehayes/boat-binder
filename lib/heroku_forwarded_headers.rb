# Heroku terminates TLS and overwrites X-Forwarded-Proto and X-Forwarded-Port.
# Neither Rack's other scheme hints nor a forwarded host come from that router.
class HerokuForwardedHeaders
  def initialize(app)
    @app = app
  end

  def call(env)
    env.delete("HTTP_FORWARDED")
    env.delete("HTTP_X_FORWARDED_HOST")
    env.delete("HTTP_X_FORWARDED_SSL")
    env.delete("HTTP_X_FORWARDED_SCHEME")

    # Require a single, consistent pair. Puma may already have inferred HTTPS
    # from one of the discarded headers, so don't fall back to rack.url_scheme.
    unless env["HTTP_X_FORWARDED_PROTO"] == "https" && env["HTTP_X_FORWARDED_PORT"] == "443"
      env["HTTP_X_FORWARDED_PROTO"] = "http"
      env["HTTP_X_FORWARDED_PORT"] = "80"
    end

    @app.call(env)
  end
end
