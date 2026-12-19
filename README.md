<div align="center">

<img src=".github/banner.svg" alt="BlitzChat" width="420"/>

### Real-time chat powered by the BEAM

Phoenix 1.8 · LiveView · PetalComponents · PostgreSQL

<br>

[![Elixir](https://img.shields.io/badge/Elixir-1.20-4B275F?logo=elixir&logoColor=white)](https://elixir-lang.org/)
[![Phoenix](https://img.shields.io/badge/Phoenix-1.8-FD4F00?logo=phoenixframework&logoColor=white)](https://phoenixframework.org/)
[![LiveView](https://img.shields.io/badge/LiveView-1.2-FF6B6B)](https://hexdocs.pm/phoenix_live_view/)
[![PetalComponents](https://img.shields.io/badge/PetalComponents-4.19-0EA5E9)](https://petal.build/components)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

</div>

## Overview

BlitzChat is a Phoenix LiveView chat application with per-room GenServers, guest-first access,
full-text message search, file and image attachments, scoped REST API keys, and optional
production integrations for Redis PubSub, S3 storage, email, push notifications, webhooks, and
clustering.

Visitors enter the lobby directly with an automatically generated guest identity and can edit
their display name at any time. There is no public login page.

## Stack

- Elixir 1.20 / Erlang OTP 28
- Phoenix 1.8 and Phoenix LiveView 1.2
- PetalComponents 4.19 and Tailwind CSS v4
- Alpine.js CSP build for small client-side interactions
- PostgreSQL, Ecto, and Postgres full-text search
- Hammer and ETS for rate limiting
- Oban for background jobs
- Swoosh for email, Pigeon for FCM push, Req for webhooks
- libcluster for clustering and phoenix_pubsub_redis for Redis PubSub
- ExAws S3 and Image (libvips) for attachments

## Features

- Direct guest access with friendly generated names, editable profiles, and avatars
- Public rooms with membership checks, capacity limits, and archive/delete controls
- Real-time messaging with LiveView streams, typing indicators, presence, and new-message indicator
- Markdown message rendering with PetalComponents.Chat
- Message edit/delete for authors and room managers
- Message history paging and full-text search
- File and image attachments with optional image resizing and S3 storage
- Room and API-key counts, recent messages, and live online totals in the lobby
- REST API under `/api/v1` with scoped Bearer keys
- API key management UI at `/settings/api-keys`
- Admin sign-in at `/admin/login` and LiveDashboard at `/admin/metrics`
- Structured JSON logs, Sentry integration, and Prometheus metrics
- Custom 404/500 pages, nonce-based CSP, security headers, and rate limiting

## Quick start

### Local development

```bash
git clone https://github.com/pradhankukiran/blitz-chat.git
cd blitz-chat

docker compose up -d db
mix setup
iex -S mix phx.server
```

Open http://localhost:4000. `mix setup` creates the database, runs migrations, and seeds
default rooms (**General**, **Engineering**, **Random**) with welcome messages.

To create or promote an admin account:

```bash
ADMIN_USERNAME=admin ADMIN_PASSWORD=your-password mix run priv/repo/seeds.exs
```

Then sign in at `/admin/login`.

### Environment

Copy `.env.example` to `.env` for production configuration. Required production variables:

- `DATABASE_URL`
- `SECRET_KEY_BASE`
- `PHX_HOST`
- `METRICS_TOKEN`

Common optional variables:

- `DATABASE_SSL`, `DATABASE_SSL_CA`, `POOL_SIZE`, `PORT`
- `TRUST_PROXY_HEADERS` (default `true` in production)
- `ADMIN_USERNAME`, `ADMIN_PASSWORD` (used by seeding)
- `REDIS_URL` (enables Redis PubSub adapter)
- `CLUSTER_DNS_QUERY` or `CLUSTER_STRATEGY=gossip` (enables libcluster)
- `S3_BUCKET`, `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `S3_ENDPOINT`, `S3_PUBLIC_BASE_URL`
- `SMTP_HOST`, `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_TLS`, `SMTP_SSL`, `MAIL_FROM`
- `NOTIFY_EMAIL`, `NOTIFY_WEBHOOK_URL`
- `FCM_PROJECT_ID`, `FCM_SERVICE_ACCOUNT_JSON`
- `SENTRY_DSN`

Unset optional integrations stay inactive. Attachments fall back to local files under
`priv/static/uploads` when S3 is not configured.

## Production

```bash
cp .env.example .env
docker compose -f docker-compose.prod.yml up -d --build
docker compose -f docker-compose.prod.yml exec app /app/bin/migrate
docker compose -f docker-compose.prod.yml exec app /app/bin/seed
```

The Docker image contains three release tasks:

- `/app/bin/migrate` runs Ecto migrations.
- `/app/bin/seed` idempotently seeds default rooms and welcome messages, and creates or promotes an
  admin when `ADMIN_USERNAME` is set.
- `/app/bin/server` starts the application.

On Railway, the service start command runs migrations, seeding, and then the server.

Deployment notes:

- Run migrations after every upgrade if not using the startup command above.
- `DATABASE_SSL=true` verifies TLS against the system CA store. Set `DATABASE_SSL_CA` to pin a
  custom CA, or set `DATABASE_SSL=false` on a private network.
- Rate limiting is process-local with ETS. Room GenServers are also node-local. Use one instance,
  or configure Redis PubSub and clustering for multi-node deployments.
- `TRUST_PROXY_HEADERS=true` expects a reverse proxy such as Caddy that sets forwarding headers.
  Set it to `false` if port 4000 is exposed directly.

## REST API

All endpoints are under `/api/v1` and require `Authorization: Bearer <api-key>`.

| Method | Path | Scope | Description |
|--------|------|-------|-------------|
| GET | `/rooms` | `:read` | List active rooms |
| GET | `/rooms/:id` | `:read` | Show a room |
| POST | `/rooms` | `:write` | Create a room |
| GET | `/rooms/:room_id/messages` | `:read` | List messages |
| POST | `/rooms/:room_id/messages` | `:write` | Send a message |
| GET | `/rooms/:room_id/stats` | `:read` | Live room process stats |

Errors use a consistent envelope:

```json
{ "error": { "code": "validation_failed", "message": "Invalid input", "details": { "body": ["can't be blank"] } } }
```

## Project structure

```text
lib/
├─ blitz_chat/
│  ├─ accounts/            Users, guest identities, display names
│  ├─ api_keys/            Scoped API keys
│  ├─ chat/                Rooms, messages, attachments, memberships
│  │  ├─ room_server.ex    Per-room GenServer
│  │  └─ room_supervisor.ex
│  ├─ workers/             Oban notification and webhook workers
│  ├─ mailer.ex            Swoosh mailer
│  ├─ notifications.ex     Oban job enqueueing
│  ├─ push.ex              Pigeon FCM dispatcher
│  ├─ storage.ex           S3/local attachment storage
│  ├─ uploads.ex           Image resizing
│  ├─ seeds.ex             Idempotent seed data
│  └─ release.ex           Release migrate/seed tasks
└─ blitz_chat_web/
   ├─ components/          Layouts and PetalComponents integration
   ├─ controllers/         API, health, metrics, session, error pages
   ├─ live/                LobbyLive, RoomLive, ApiKeysLive, AdminDashboardLive
   ├─ plugs/               Auth, API keys, rate limits, proxy IPs, security headers
   └─ router.ex

assets/
├─ css/app.css             Tailwind v4 + PetalComponents
├─ js/app.js               LiveView, Petal hooks, Alpine CSP
├─ js/hooks/               ScrollBottom
└─ vendor/                 alpine-csp, heroicons, topbar

config/                    config, dev, prod, runtime, test
priv/repo/migrations/      Ecto migrations
priv/repo/seeds.exs        Calls BlitzChat.Seeds.run/0
rel/overlays/bin/          server, migrate, seed
test/                      ExUnit suite
```

## Testing

```bash
mix test
mix precommit
```

The suite covers contexts, GenServers, seeding, full-text search, attachments, API keys, rate
limiting, proxy headers, CSP, REST controllers, admin sign-in, and LiveView behavior.

## Security

- Guest sessions use signed cookies; no public login page is exposed.
- Admin routes require an admin session; `/admin/login` uses bcrypt password checks.
- Nonce-based CSP with no `unsafe-eval`; Alpine.js uses the CSP build.
- CSRF protection on mutating browser routes.
- WebSocket-only LiveView transport with `check_origin` pinned to `PHX_HOST`.
- Room membership, capacity, archived-room, and author/manager checks.
- API keys are SHA-256 hashed, scoped, expirable, and revocable.
- Rate limits on auth, API writes, and LiveView events.
- Request body limits and message length limits.
- Required secrets fail fast at startup when missing.

## Observability

| Endpoint | Purpose |
|----------|---------|
| `/health` | Liveness check |
| `/ready` | Database and supervisor readiness |
| `/metrics` | Token-protected Prometheus scrape |
| `/admin/metrics` | LiveDashboard (admin only) |

Sentry captures errors when `SENTRY_DSN` is configured. Production logs use structured JSON.

## License

[MIT](LICENSE) © Kiran Kumar Pradhan
