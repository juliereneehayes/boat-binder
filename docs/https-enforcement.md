# HTTPS enforcement and owner acceptance

Shared staging and production both run Rails in production mode. [Heroku terminates TLS at the router](https://devcenter.heroku.com/articles/http-routing) and forwards both protocols to the dyno over HTTP. [Heroku's TLS guidance](https://help.heroku.com/J2R1S4T8/can-heroku-force-an-application-to-use-ssl-tls) says the router overwrites `X-Forwarded-Proto` and `X-Forwarded-Port` and leaves redirection to the application.

`PublicSite` wraps the response for indexing. `HerokuForwardedHeaders` runs immediately before [`ActionDispatch::SSL`](https://api.rubyonrails.org/classes/ActionDispatch/SSL.html), ahead of static files, sessions and routing. Keep `force_ssl` enabled. Enabling `assume_ssl` inserts `ActionDispatch::AssumeSSL` first and overwrites the router's scheme and port with HTTPS values, preventing Rails from redirecting HTTP.

## Trust boundary

- Only the router should reach the dyno. The app uses the routed `Host` and requires a single `https` and `443` pair for forwarded HTTPS. It discards alternate scheme and host headers that Rack or Rails could otherwise prefer. Client IP handling stays unchanged.
- Missing, malformed, multiple or inconsistent forwarding values become `http` and `80` together. This keeps downstream metadata consistent. Rails 8.1.4.1 resolves the request port from the host or scheme and overrides Rack 3.2.9's forwarded-port lookup. A malformed forwarded port alone did not change the Rails redirect in local tests.
- Heroku documents overwriting the forwarded pair. Its [routing contract](https://devcenter.heroku.com/articles/http-routing#heroku-headers) does not guarantee removal of an explicit port in `Host`. If a numeric suffix such as `:8443` reaches Rails, the default SSL redirect would copy it. The [Rails redirect port](https://api.rubyonrails.org/classes/ActionDispatch/SSL.html) is fixed at 443, so the destination omits the port. The incoming host and HTTPS origin used for CSRF checks remain unchanged.
- Forwarded headers alone cannot authenticate a proxy. Direct access or an intermediary that supplies false TLS metadata would invalidate this model. A proxy that strips the pair or uses HTTP to reach Heroku for HTTPS visitors can cause repeated redirects. Recheck this contract before changing proxies.
- Rails returns 301 for GET and HEAD and 308 for other HTTP methods. A redirect cannot protect data already sent in the first request. Use HTTPS links and endpoints from the start.

## How to check

Use a signed-out client without cached redirects, HSTS upgrades, cookies or credentials. The tables use GET with curl’s default `Accept: */*` header. Check each scheme separately with certificate verification on and redirect following off. For example, run `curl -q -sS -o /dev/null -w '%{http_code} %{redirect_url}\n' 'http://staging.boat-binder.com/session/new?source=a%2Fb&tag=1&tag=2'`. Repeat with HTTPS and inspect response headers privately. Never use real tokens, private identifiers or form data over HTTP.

In both tables, **301** on a Rails host means the first response points to HTTPS on the **same host**, with the same path and query string, no application page and no cookies. Include the example query on each Rails host. Check HEAD as well as GET. Follow each Location separately to confirm termination. For Rails HTTPS responses expect `Strict-Transport-Security: max-age=63072000; includeSubDomains` and Secure on every cookie. Verify the [discovery and indexing checks](search-indexing.md) including static assets and errors.

## Shared staging after merge and automatic deployment of main

Use `staging.boat-binder.com`. All responses carry `X-Robots-Tag: noindex`. Marketing analytics stays off.

| Path | HTTP | HTTPS first response |
| --- | --- | --- |
| `/`, `/vessels` | 301 | 302 to HTTPS `/session/new` on staging, then 200 |
| `/session/new`, `/signup` | 301 | 200, forms load |
| `/marketing-preview` | 301 | 200, no canonical |
| `/robots.txt` | 301 | 200, no sitemap reference |
| `/sitemap.xml`, `/missing-marketing-page` | 301 | 404 |
| `/up`, `/icon.png` | 301 | 200 |

On staging, confirm that client-supplied forwarding headers cannot change the scheme, hostname or redirect port. Repeat the HTTP example with an explicit `:80` in the staging Host header. Expect `https://staging.boat-binder.com/session/new?source=a%2Fb&tag=1&tag=2` with no port suffix. Check a normal same-origin HTTPS form submission for unexpected CSRF rejection. The local production middleware tests cover nonstandard Host ports and malformed forwarded metadata that the router may reject or overwrite.

If an existing Heroku hostname is used for health monitoring, check both schemes on its `/up` endpoint too. Monitors requiring a direct 200 must use HTTPS.

Use designated staging accounts over HTTPS to verify signup, sign-in, MFA, return to a protected page, session continuity and sign-out. Check Secure, HttpOnly and SameSite flags on session cookies, normal CSRF rejection and denial of cross-account access. Check that test mail and Stripe test-mode Checkout, reactivation and portal links use the staging HTTPS app host. Verify a signed Stripe test delivery succeeds directly at `https://staging.boat-binder.com/webhooks/stripe`.

## Production after separate approval and release

| Host and path | HTTP | HTTPS first response |
| --- | --- | --- |
| `boat-binder.com/` | 301 to HTTPS www | 301 to HTTPS www, then 200 |
| `www.boat-binder.com/` with and without campaign parameters | 301 | 200, clean www canonical, configured analytics only on marketing HTML |
| www `/robots.txt`, `/sitemap.xml` | 301 | 200, robots advertises the www sitemap and XML lists only the canonical homepage |
| www `/signup` | 301 | 200, noindex, no marketing analytics |
| `app.boat-binder.com/`, app `/vessels` | 301 | 302 to HTTPS app `/session/new`, then 200 |
| app `/session/new`, `/robots.txt` | 301 | 200, noindex, no sitemap reference or marketing analytics |
| app `/sitemap.xml` | 301 | 404, noindex |
| www and app `/up`, `/icon.png` | 301 | 200, noindex |
| www and app `/missing-marketing-page` | 301 | 404, noindex |

The apex redirect is external. [Known apex limitations](search-indexing.md#existing-apex-forwarding-limitations) include lost query parameters and 404s on deep paths. This change cannot repair those requests. Use www for campaigns.

Check certificate validity on each hostname. [Heroku ACM](https://devcenter.heroku.com/articles/automated-certificate-management) handles its challenge paths before the application where enabled. Rails needs no HTTP exception. Verify renewal status separately for externally managed certificates.

Mail and billing return links retain HTTPS with `APP_HOST`. Confirm the next normal [Stripe webhook](https://docs.stripe.com/webhooks) delivery to `https://app.boat-binder.com/webhooks/stripe` receives a direct 2xx. Stripe treats redirects as failures. Keep the existing raw-body signature check and webhook-only CSRF exception. Do not trigger live payments or replay live events for acceptance.

## Rollback

Stop rollout on unexpected HTTP content, a redirect loop, a wrong host, or an HTTPS session, health or webhook regression. Prefer correcting the issue in a reviewed follow-up. If service restoration requires a revert, revert this change through a reviewed PR with required CI, then repeat staging acceptance. Production rollback needs separate owner approval. A full revert restores the HTTP exposure. Recheck affected hosts and webhook deliveries, and prioritize a corrected release. No migrations, data restoration, DNS, certificate, HSTS policy or Heroku configuration changes are required.
