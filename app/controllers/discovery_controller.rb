class DiscoveryController < ApplicationController
  allow_unauthenticated_access only: %i[robots sitemap]

  def robots
    # Crawlers must be able to fetch a response to see its noindex header.
    rules = "User-agent: *\nDisallow:\n"
    if PublicSite.production_marketing_host?(request.host)
      rules += "Sitemap: #{PublicSite.url("/sitemap.xml")}\n"
    end
    render plain: rules
  end

  def sitemap
    render formats: [ :xml ], layout: false
  end
end
