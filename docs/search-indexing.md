# Search indexing

The marketing homepage at `https://boat-binder.com/` is the sole approved search result. Its feature and pricing sections share that URL. The `www` homepage declares the apex URL as its canonical. Signup and sign-in start account workflows. The dashboard, customer and vessel records, managed service, billing, administration, token links, webhooks, health checks, and staging preview all fall outside the sitemap.

For a new public marketing page, implement its marketing action and view, add its action and static path to `PublicSite::PAGE_PATHS`, and update the expected URLs in `test/integration/search_discovery_test.rb`. This registers the host-constrained route, supplies the HTML canonical, and includes the page in the next sitemap response. Review the page's audience before adding it. The sitemap omits `lastmod` because the app has no reliable per-page content revision date.

Staging runs Rails in production mode. Discovery therefore checks both the Rails environment and the marketing hostname. On other hosts and in development, Rails sends `X-Robots-Tag: noindex`, including on static files. The empty `Disallow` in robots.txt lets Google fetch that directive. Authentication and record authorization continue to control who can read data. [Google's noindex guidance](https://developers.google.com/search/docs/crawling-indexing/block-indexing)

## Owner acceptance after merge to shared staging

- Fetch `/robots.txt` on staging. Expect HTTP 200 and no sitemap declaration.
- Fetch `/sitemap.xml` on staging. Expect HTTP 404. Fetch `/marketing-preview` and confirm it still renders with `X-Robots-Tag: noindex`.
- Open the staging root and a protected vessel index in a signed-out browser. Both should redirect to sign-in.

## Verification after a separately approved production release

1. Fetch `https://boat-binder.com/robots.txt` and its `www` counterpart. Both should return HTTP 200 and advertise `https://boat-binder.com/sitemap.xml`.
2. Fetch that sitemap signed out. Expect HTTP 200, XML content, and one `loc` containing `https://boat-binder.com/`. There should be no customer URLs, query strings, alternate hosts, or modification dates.
3. Open each listed URL signed out. Confirm HTTP 200 without a redirect, one matching HTML canonical, and no robots header or meta tag that blocks indexing. The `www` homepage should still declare the apex canonical.
4. Check the application host signed out. Its root should redirect to sign-in, its sitemap should return 404, and sign-in should carry `X-Robots-Tag: noindex`.

## Submit to Google Search Console

With owner access, open the verified Boat Binder domain property or the `https://boat-binder.com/` URL-prefix property. Open **Sitemaps**, enter `https://boat-binder.com/sitemap.xml` under **Add a new sitemap** (enter `sitemap.xml` if the prefix is supplied), and select **Submit**. After Google reads it, check for **Success** and one discovered page. Use **URL inspection** on the homepage to check indexing and Google's selected canonical. Google periodically refetches the same sitemap URL. [Google Search Console Sitemaps report](https://support.google.com/webmasters/answer/7451001)
