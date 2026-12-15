# The marketing route, HTML canonical and sitemap all use this list. Only
# add actions serving public, canonical pages with no required parameters.
class PublicSite
  CANONICAL_HOST = "boat-binder.com"
  MARKETING_HOSTS = [ CANONICAL_HOST, "www.#{CANONICAL_HOST}" ].freeze
  PAGE_PATHS = { "show" => "/" }.freeze

  def self.url(path)
    "https://#{CANONICAL_HOST}#{path}"
  end

  def self.production_marketing_host?(host)
    Rails.env.production? && MARKETING_HOSTS.include?(host)
  end

  def initialize(app)
    @app = app
  end

  # Cover static files, redirects, error pages and Rails endpoints alike.
  def call(env)
    status, headers, body = @app.call(env)
    request = ActionDispatch::Request.new(env)
    if status < 400 && PublicSite.production_marketing_host?(request.host) &&
        (PAGE_PATHS.value?(request.path) || %w[/sitemap.xml /robots.txt].include?(request.path))
      return [ status, headers, body ]
    end

    [ status, headers.merge("x-robots-tag" => "noindex"), body ]
  end
end
