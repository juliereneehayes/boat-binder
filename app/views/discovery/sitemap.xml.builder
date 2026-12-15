xml.instruct!
xml.urlset(xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9") do
  PublicSite::PAGE_PATHS.each_value do |path|
    xml.url { xml.loc PublicSite.url(path) }
  end
end
