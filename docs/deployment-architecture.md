# Deployment Architecture Review

This review documents the current Boat Binder deployment shape, including the established shared
staging workflow. It is documentation-only: it does not change deployment behavior or introduce new
infrastructure.

## Current Architecture

Boat Binder is a Rails 8.1 application deployed with Heroku-oriented process files. The production process model in `Procfile` defines:

- `web: bundle exec puma -C config/puma.rb`
- `worker: bin/jobs --mode async`
- `release: bin/rails db:migrate`

Local development uses `Procfile.dev` with Rails and Tailwind watchers through `bin/dev`.

Production Rails configuration lives in `config/environments/production.rb` and currently assumes a Heroku-style runtime:

- `RAILS_ENV=production`
- `SECRET_KEY_BASE` supplied as an environment-specific Heroku config var
- [HTTPS enforcement](https-enforcement.md) with `config.force_ssl = true` after validating the router protocol and port
- logs emitted to STDOUT
- assets served with long-lived cache headers
- Active Storage service set to `:amazon`
- Action Mailer configured for SMTP delivery
- Solid Cache, Solid Queue, and Solid Cable enabled through database-backed adapters

PostgreSQL is the only configured database adapter. Production has one primary database configuration
backed by `DATABASE_URL`; application data, Solid Cache, Solid Queue, and Solid Cable all use that
connection. Their tables are maintained by ordinary migrations in `db/migrate`, so the Heroku release
command `bin/rails db:migrate` initializes a fresh database and upgrades an existing database through
one tracked path. The former component-specific schema files and logical aliases were removed because
Rails tracks initialization at the physical database level, making separate schema dumps unreliable
when every alias points to the same PostgreSQL database.

Active Storage uses local disk in development, test disk storage in test, and S3 in production. The S3 service reads:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `AWS_REGION`
- `AWS_BUCKET`

Transactional email is production-only SMTP through Mailgun-compatible settings:

- `SMTP_ADDRESS`
- `SMTP_PORT`
- `SMTP_DOMAIN`
- `SMTP_USERNAME`
- `SMTP_PASSWORD`
- `MAIL_FROM`
- `APP_HOST`

Production mailer URL helpers use `APP_HOST` with `https`. Development uses `localhost:3000`; test uses `example.com`.

Stripe is configured centrally in `config/initializers/stripe.rb` and `Billing::StripeConfiguration`. Production stores Stripe values in Heroku config vars. The initializer reads environment variables first and retains its existing Rails-credentials fallback:

- `STRIPE_SECRET_KEY`
- `STRIPE_PUBLISHABLE_KEY`
- `STRIPE_WEBHOOK_SECRET`
- `STRIPE_LIVEMODE`
- `STRIPE_SELF_MANAGED_MONTHLY_PRICE_ID`
- `STRIPE_SELF_MANAGED_ANNUAL_PRICE_ID`

The Stripe webhook endpoint is `POST /webhooks/stripe`. It is unauthenticated, skips CSRF only for
that webhook action, verifies the raw request body using Stripe's official signature verification,
and records minimized event metadata in `billing_webhook_events`. Checkout and subscription lifecycle
events reconcile verified Stripe state into the local `Subscription`; unknown and intentionally
deferred events are recorded as ignored. `STRIPE_LIVEMODE` prevents test/live-mode crossover. Local
`Subscription` records remain the source of truth for access; normal application requests do not call
Stripe.

Rails signing uses `SECRET_KEY_BASE` from the production Heroku environment. Production intentionally
does not set `RAILS_MASTER_KEY`, and the repository no longer carries `config/credentials.yml.enc` as
an alternate source. Retired signing and master keys must not be restored as fallbacks.

GitHub Actions CI runs on pull requests and pushes to `main`. It includes separate jobs for Ruby security scanning, importmap audit, RuboCop, Rails tests, and system tests. CI uses PostgreSQL service containers and does not deploy the app. After an approved pull request is merged and required checks complete, the existing Heroku GitHub integration automatically deploys `main` to the separate shared staging app. Feature and pull-request branches do not deploy directly to shared staging.

Documentation currently includes:

- `README.md` for project overview, setup, and verification commands
- the authoritative [private configuration guide](https://github.com/juliereneehayes/boat-binder-internal/blob/main/docs/configuration.md) for environment variables
- the authoritative [private email guide](https://github.com/juliereneehayes/boat-binder-internal/blob/main/docs/email.md) for Mailgun SMTP setup
- `docs/stripe.md` for Stripe webhook setup

Ordinary `db/seeds.rb` is non-destructive outside production and aborts immediately in production.
The historical Build Week authenticated demo and its destructive reset path have been retired. No
demo population task or credential configuration remains in the application. Future public demo
work is separately owned by #103.

## Current Strengths

- Production runtime configuration is environment-variable driven and does not hardcode credentials.
- Production signing has one explicit source of truth in the `SECRET_KEY_BASE` Heroku config var.
- Email, Stripe, S3, and app host values are already externalized.
- Stripe webhook processing has a clear boundary, signature verification, idempotent receipt storage, and privacy-conscious logging/filtering.
- Rails uses account-local timezone helpers for user-facing dates.
- CI is reasonably complete for a small Rails SaaS: tests, system tests, linting, Brakeman, Bundler Audit, and importmap audit.
- The Heroku release phase runs migrations automatically.
- Fresh and existing databases use the same standard migration path for application and Solid tables.

## Current Limitations

- The separate Heroku staging app has no dedicated Rails environment file or checked-in staging
  configuration in the repository.
- CI validates code but does not run post-deploy smoke checks. Human staging acceptance follows the
  automatic deployment of `main` by the existing Heroku GitHub integration.
- Production host authorization is still commented out. That may be acceptable behind Heroku routing, but staging should force an explicit decision for allowed hosts.
- Production email configuration uses `ENV.fetch`, so a staging app using the production environment will fail to boot unless all SMTP and `APP_HOST` variables are present.
- Production Active Storage uses one generic `:amazon` service. Staging needs a distinct bucket or prefix to avoid mixing user uploads with production files.
- The Stripe documentation currently names the production webhook URL directly. Staging will need its own endpoint, webhook signing secret, and test-mode Price IDs once Checkout is introduced.
- The repository documents Stripe plan Price ID environment variables, but this checkout does not yet contain an application plan catalog implementation. Staging work should reconcile the docs with the eventual billing-plan code before Checkout.
- The dedicated Solid Queue worker must be scaled explicitly in each Heroku formation; deploying the `Procfile` alone does not start it.
- The current production-mode staging recommendation intentionally prohibits `db:seed`. A future
  public or staging demo must be designed independently under #103 rather than weakening the
  production guard or restoring the retired contest workflow.

## Environment Assumptions Discovered

The following values or behaviors require environment-specific handling:

- The canonical marketing origin is `https://www.boat-binder.com/`. See the [search indexing release checks](search-indexing.md).
- `APP_HOST` controls email and service-visit report links.
- `SECRET_KEY_BASE` is required in production and must be unique to that environment.
- the [private email guide](https://github.com/juliereneehayes/boat-binder-internal/blob/main/docs/email.md) uses `app.boat-binder.com` in sanitized SMTP examples.
- `docs/stripe.md` documents `https://app.boat-binder.com/webhooks/stripe` as the production webhook endpoint.
- Production mail delivery requires Mailgun SMTP variables.
- Production uploads require S3 variables and a bucket.
- Stripe webhook verification requires `STRIPE_WEBHOOK_SECRET`.
- Stripe API key configuration is optional at boot but required for future Stripe-dependent operations.
- Host authorization is not explicitly configured in production.
- `config.cache.yml` namespaces cache entries by `Rails.env`; staging using `RAILS_ENV=production` would share the namespace name `production` unless isolated by database or future configuration.

## Recommended Architecture

Use three explicitly separated operational environments:

```text
Development
  -> Staging
  -> Production
```

### Development

- Local Rails with `RAILS_ENV=development`
- Local PostgreSQL databases
- Local disk Active Storage
- Test or sandbox Mailgun/SMTP only when intentionally testing email
- Stripe CLI forwarding to `localhost:3000/webhooks/stripe`
- Test-mode Stripe keys only

### Staging

Use the existing separate shared Heroku staging app, running the same Rails production environment:

- `RAILS_ENV=production`
- separate `DATABASE_URL`
- separate S3 bucket, such as `boat-binder-staging`
- separate Mailgun domain or sandbox-compatible SMTP credentials
- staging `APP_HOST`, such as `staging.boat-binder.com` or the Heroku app hostname
- separate staging `SECRET_KEY_BASE` that is never shared with production
- separate Stripe test-mode webhook endpoint and signing secret
- Stripe test-mode Price IDs
- `STRIPE_LIVEMODE=false`
- no demo reset task or retired Build Week configuration

Running staging with `RAILS_ENV=production` keeps Rails behavior close to production. A separate `staging.rb` environment could be added later if the app needs visible environment banners, different caching, or more permissive diagnostics, but it also increases configuration drift. For Phase 1 staging, a distinct Heroku app with production Rails behavior and separate config vars is the simpler and safer path.

Recommended staging process types:

- keep `web` and `release`
- run exactly one `worker` process from the `Procfile`
- do not enable a Solid Queue executor inside Puma

### Production

Keep the current Heroku production app as the live environment:

- production PostgreSQL
- production-only `SECRET_KEY_BASE` stored as a Heroku config var
- production S3 bucket
- production Mailgun SMTP credentials
- production `APP_HOST`
- production Stripe live-mode keys and webhook signing secret when billing goes live
- production Stripe live-mode Price IDs and `STRIPE_LIVEMODE=true`
- one explicitly scaled Solid Queue `worker` process before queued transactional work is enabled
- no production demo-data reset path or configuration

## Solid Queue Runtime

### Selected executor

Boat Binder uses one dedicated Heroku worker process:

```text
worker: bin/jobs --mode async
```

`bin/jobs` is the executable supplied by the installed Solid Queue gem. Async supervisor mode keeps
the dispatcher, scheduler, and one three-thread worker in a single Heroku process. The process is
separate from Puma, so customer-critical jobs do not compete directly with request handling or stop
whenever the web process restarts.

Do not set `SOLID_QUEUE_IN_PUMA`. Puma is intentionally not a second executor path. Running both
would add unnecessary polling and resource use and would make process ownership harder to observe.

The Puma plugin was considered because it avoids another Heroku process charge, but it couples job
availability and restarts to the web dyno. The default forked `bin/jobs` mode was also considered,
but it starts separate supervised processes and can multiply memory and database-pool usage. The
dedicated async worker preserves web/queue isolation while keeping resource use appropriate for the
current MVP workload.

### Database and process budget

Solid Queue 1.4.0 uses the same PostgreSQL database as application data. Its tables are already in
the primary schema and are maintained by the normal migration path; this runtime change needs no
schema migration or additional data service.

The default worker uses three execution threads. Solid Queue reserves additional capacity for
polling and heartbeats, so `config/database.yml` keeps a five-connection pool. The current single
Puma process also has a five-connection pool. Staging and production each allow 20 PostgreSQL
connections, leaving approximately ten connections of headroom with one web and one async worker
process at current settings. Recheck this budget before increasing `RAILS_MAX_THREADS`, adding Puma
processes, or increasing queue concurrency.

One continuously running Basic worker adds one billed dyno per environment, currently up to $7 per
month and prorated by runtime. It does not require Redis or another add-on. Confirm the current
[Heroku dyno price](https://www.heroku.com/pricing/) before rollout.

### Deployment and smoke verification

After an approved pull request merges, allow the existing Heroku GitHub integration to deploy
`main`. The human owner then performs staging acceptance. When an explicitly authorized operational
change requires enabling the worker, enable exactly one; a `Procfile` declaration does not alter the
running formation by itself:

```sh
heroku ps:scale worker=1:Basic --app boat-binder-staging
heroku ps --app boat-binder-staging
heroku logs --tail --ps worker --app boat-binder-staging
```

Use the argument-free smoke job. It records only a static completion marker and does not accept or
log customer identifiers:

```sh
heroku run 'bin/rails runner "job = Operations::QueueSmokeJob.perform_later; puts job.job_id"' --app boat-binder-staging
```

Confirm the worker log contains `solid_queue_smoke result=completed`. Queue health can be inspected
without printing job arguments or payloads:

```sh
heroku run 'bin/rails runner "puts({ ready: SolidQueue::ReadyExecution.count, claimed: SolidQueue::ClaimedExecution.count, failed: SolidQueue::FailedExecution.count, unfinished: SolidQueue::Job.where(finished_at: nil).count })"' --app boat-binder-staging
```

Failed jobs remain represented in `solid_queue_failed_executions`; Solid Queue does not retry them
automatically unless the job defines Active Job retry behavior. Investigate a specific failed job in
an authenticated Rails console without copying its serialized arguments or full exception into an
issue or shared log. Retry or discard only the verified record, never the queue tables in bulk.

To verify persistence across a restart safely, scale the staging worker to zero, enqueue the harmless
smoke job, confirm one ready/unfinished job exists, and scale the worker back to one. The static
completion marker should appear after startup and the ready count should return to zero. Solid Queue
stores jobs in PostgreSQL, and graceful `TERM` handling returns unfinished work to the queue. Do not
run destructive queue-table cleanup commands during this check.

After staging passes and production deployment is separately approved by the human owner, repeat the
process inspection, one-worker scaling, harmless smoke job, backlog check, web health check, and
connection-headroom review for production. Do not enqueue customer notification jobs until the
production worker is confirmed healthy.

### Rollback

Scale the worker to zero before reverting the runtime commit:

```sh
heroku ps:scale worker=0 --app boat-binder-staging
heroku ps:scale worker=0 --app boat-binder
```

Scaling down or reverting the `Procfile` does not delete queued or failed jobs. Preserve those rows
for inspection and resume them only after a healthy executor is restored. No database rollback or
customer-data migration is involved.

## Recommended Deployment Flow

1. Open or update a pull request from a feature branch after appropriate local verification.
2. Require GitHub Actions CI to pass.
3. Obtain human approval and resolve review conversations.
4. Merge to `main`.
5. Allow the existing Heroku GitHub integration to deploy `main` automatically to shared staging.
   Feature and pull-request branches do not deploy directly to shared staging.
6. Have the human owner run staging acceptance checks:
   - login
   - dashboard load
   - create/edit a vessel record
   - upload a safe test file/photo
   - request a password reset or invitation in staging email mode
   - send a Stripe CLI/Dashboard test webhook to staging
7. Treat production deployment as a separate, explicitly human-approved action.
8. After that approval and deployment, confirm release-phase migrations, the one-worker formation,
   queue health, and production web health.

The existing Heroku GitHub integration is the deployment path from `main` to shared staging. A future
Review App workflow could provide pull-request-specific environments only if it is separately
designed and approved; until then, shared staging represents `main` only.

## Environment Separation Recommendations

- Use separate Heroku apps for staging and production.
- Use separate `SECRET_KEY_BASE` values. Staging and production must never share Rails signing secrets.
- Use separate PostgreSQL databases.
- Use separate S3 buckets. Do not share production uploads with staging.
- Use separate Mailgun sending domains or clearly labeled staging sender addresses.
- Use Stripe test mode for staging. Do not point staging at live Stripe webhooks or live Price IDs.
- Use separate webhook endpoints and secrets:
  - production: `https://app.boat-binder.com/webhooks/stripe`
  - staging: `https://staging.boat-binder.com/webhooks/stripe` or the chosen staging host
- Use separate `APP_HOST` values so all email links route to the correct environment.
- Do not restore the retired Build Week task or configuration in staging or production. Any future
  demo belongs to #103 and requires a separate design and security review.
- Document which environment may contain fictional/demo data and which must not.

## Documentation Follow-Up

- Update `README.md` with the staging URL and the high-level deployment flow.
- Historical proposal (not an approved current task): expand the [private configuration guide](https://github.com/juliereneehayes/boat-binder-internal/blob/main/docs/configuration.md) into per-environment config var tables.
- Historical proposal: review staging SMTP guidance and sender/domain expectations in the [private email guide](https://github.com/juliereneehayes/boat-binder-internal/blob/main/docs/email.md) if separately needed.
- Update `docs/stripe.md` with staging webhook endpoint setup, test-mode secret handling, and event verification steps.
- Add a deployment runbook that covers staging deploy, smoke tests, production promotion, rollback, and release-phase migration checks.
- If #103 adds a future demo, document its isolated data lifecycle without weakening ordinary seed
  protections.

## Risks And Open Questions

- Confirm database connection headroom before increasing web or queue concurrency beyond the documented one-process defaults.
- Confirm whether production uses a dedicated S3 bucket and whether staging should use a separate AWS account, IAM user, bucket, or prefix.
- Confirm whether Mailgun staging should send real email, use a sandbox, or redirect to internal test recipients.
- Decide whether staging should run `RAILS_ENV=production` or a dedicated Rails `staging` environment. The recommendation is `RAILS_ENV=production` for parity unless a concrete staging-only need appears.
- Decide whether host authorization should be explicitly configured once staging and production domains are finalized.
- Reconcile Stripe plan Price ID documentation with the application plan catalog when the plan catalog is present in the deployed branch.

## Follow-Up Work

Recommended implementation order:

1. Confirm the shared staging app retains environment-specific secrets, storage, email, database, and
   Stripe test-mode configuration. Do not restore retired Build Week configuration.
2. Add a deployment runbook covering human staging acceptance, separately approved production
   deployment, rollback, and release-phase migration checks.
3. Add explicit host authorization for finalized production and staging domains if appropriate.
4. Add environment-specific observability checks for email delivery, Stripe webhook receipt,
   background jobs, and Active Storage uploads.
