# Search indexing

The marketing homepage at `https://www.boat-binder.com/` is the sole approved search result. Its feature and pricing sections share that URL. Rails recognizes both marketing hostnames and declares the clean `www` URL on both, including campaign visits. Signup and sign-in start account workflows. The dashboard, customer and vessel records, managed service, billing, administration, token links, webhooks, health checks, and staging preview all fall outside the sitemap.

## Register a marketing page

Review the intended audience first. For each indexable page, implement a marketing action and view, register its action and static path in `PublicSite::PAGE_PATHS`, and update the expected URLs in `test/integration/search_discovery_test.rb`. The entry creates the host-constrained route, supplies its canonical and includes it in the next sitemap response. The layout deliberately raises for a missing registration on marketing hosts. The sitemap omits `lastmod` because the app has no reliable per-page revision date.

The staging preview is the sole route exception. It reuses the homepage action, omits the canonical and sends `X-Robots-Tag: noindex`. Explicitly review and test any new non-indexable exception, including its host constraint and metadata.

Staging runs Rails in production mode. Discovery checks both the Rails environment and the marketing hostname. The empty `Disallow` lets crawlers fetch the `noindex` directive. That directive controls search visibility and cannot replace authentication or record authorization. Any future proxy or CDN serving responses outside Rails must preserve this policy, including on static assets and errors. [Google's noindex guidance](https://developers.google.com/search/docs/crawling-indexing/block-indexing)

## Owner acceptance after merge to shared staging

Use signed-out HTTPS GETs against the external endpoints in both checklists. Inspect the first response before following redirects. For example, run `curl -sS -D - -o /dev/null https://staging.boat-binder.com/icon.png`. Check HTML and XML bodies separately. Keep cookies and private data out of public reports.

On `staging.boat-binder.com`, verify **every response below** carries `X-Robots-Tag: noindex`.

| Path | HTTP status | Additional checks |
| --- | --- | --- |
| `/marketing-preview` | 200 | Marketing HTML renders without a canonical link. |
| `/icon.png` and a fingerprinted CSS asset from the preview | 200 | Confirm image and stylesheet content types. |
| `/robots.txt` | 200 | Plain text, empty Disallow, no Sitemap line. |
| `/sitemap.xml` and `/missing-marketing-page` | 404 | No sitemap content. |
| `/` and `/vessels` | 302 | Location points to `/session/new`. |

## Verification after a separately approved production release

Use GET with certificate verification enabled and redirects disabled. The three public discovery endpoints on `www` must each return 200 on the first response. Only the production `www` route serves the sitemap.

| HTTPS host and path | HTTP status | Headers and content |
| --- | --- | --- |
| `www.boat-binder.com/` and `www.boat-binder.com/?utm_source=acceptance` | 200 | HTML, one canonical pointing to `https://www.boat-binder.com/`, no noindex header or meta directive. |
| `www.boat-binder.com/robots.txt` | 200 | Plain text, empty Disallow, Sitemap points to `https://www.boat-binder.com/sitemap.xml`. |
| `www.boat-binder.com/sitemap.xml` | 200 | XML, one `loc` containing `https://www.boat-binder.com/`. Verify each listed URL returns 200 directly and declares itself canonical. |
| `www.boat-binder.com/missing-marketing-page` | 404 | `X-Robots-Tag: noindex`. |
| `app.boat-binder.com/` | 302 | Location points to `/session/new`, with `X-Robots-Tag: noindex`. |
| `app.boat-binder.com/session/new` and `app.boat-binder.com/robots.txt` | 200 | Both send `X-Robots-Tag: noindex`. Sign-in renders and robots omits the sitemap. |
| `app.boat-binder.com/sitemap.xml` and `app.boat-binder.com/missing-marketing-page` | 404 | `X-Robots-Tag: noindex`. |

## Existing apex forwarding limitations

GoDaddy forwards the apex homepage to `www`. External checks found that forwarding drops query parameters and representative apex deep paths return 404. Rails tests for the apex describe requests that reach Rails directly. Use the `www` origin for campaign and discovery URLs.

The marketing trial link resolves to `/signup` on the serving host. Sign-in links target the app host. Verification, invitation, password reset and billing return URLs use the configured application host. The documented production Stripe webhook also uses the app host. No repository-owned customer workflow requires an apex deep path, so the observed forwarding behavior does not block this release. Separately assess any previously distributed campaign links, bookmarks or external integrations that target the apex.

## Submit to Google Search Console

With owner access, open the verified Boat Binder domain property or the `https://www.boat-binder.com/` URL-prefix property. Open **Sitemaps**, enter `https://www.boat-binder.com/sitemap.xml` under **Add a new sitemap** (enter `sitemap.xml` if the prefix is supplied), and select **Submit**. After Google reads it, check for **Success** and one discovered page. Use **URL inspection** on the homepage to check indexing and Google's selected canonical. Google periodically refetches the same sitemap URL. [Google Search Console Sitemaps report](https://support.google.com/webmasters/answer/7451001)
