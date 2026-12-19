# Operations

## Migrations

Run migrations on every release:

```bash
bin/migrate
```

Roll back one version in an emergency:

```bash
bin/blitz_chat eval 'BlitzChat.Release.rollback(BlitzChat.Repo, 20261219000005)'
```

For Railway, the app service start command already runs migrations and idempotent seeds before
starting the server.

## Seed data

```bash
bin/seed
```

Seeding is idempotent. It creates the default rooms (General, Engineering, Random) with welcome
messages and creates or promotes an admin when `ADMIN_USERNAME` is set.

## Backups and restore

Postgres data lives in the `db_data` volume in Docker Compose.

```bash
docker compose -f docker-compose.prod.yml exec db \
  pg_dump -U blitz_chat blitz_chat_prod > backup-$(date +%F).sql

cat backup-YYYY-MM-DD.sql | docker compose -f docker-compose.prod.yml exec -T db \
  psql -U blitz_chat blitz_chat_prod
```

Test restores periodically in a non-production database.

## Load check

With the app running and a valid API key:

```bash
./scripts/load_check.sh
```

The script sends concurrent message requests to a room. Configure `BASE_URL`, `API_KEY`, and
`ROOM_ID` if the defaults do not match your environment. This is a smoke check; use a dedicated
load-testing tool for formal benchmarks.

## Health and observability

| Endpoint | Purpose |
|----------|---------|
| `/health` | Liveness |
| `/ready` | DB and supervisor readiness |
| `/metrics` | Prometheus scrape (bearer token or `x-metrics-token`) |
| `/admin/metrics` | Phoenix LiveDashboard (admin session) |

Set `SENTRY_DSN` to capture exceptions in Sentry. Structured JSON logs are enabled in production.

## Optional integrations

- Set `REDIS_URL` to switch PubSub to Redis. Use `CLUSTER_DNS_QUERY` or
  `CLUSTER_STRATEGY=gossip` to enable libcluster.
- Set `S3_BUCKET`, AWS credentials, and optionally `S3_ENDPOINT`/`S3_PUBLIC_BASE_URL` to store
  attachments in S3. Without S3, uploads fall back to local `priv/static/uploads`.
- Set `SMTP_HOST` and credentials for Swoosh email delivery.
- Set `NOTIFY_EMAIL` and/or `NOTIFY_WEBHOOK_URL` for Oban-backed notifications.
- Set `FCM_PROJECT_ID` and `FCM_SERVICE_ACCOUNT_JSON` to enable Pigeon FCM push dispatchers.
