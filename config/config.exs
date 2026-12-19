# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :blitz_chat,
  ecto_repos: [BlitzChat.Repo],
  generators: [timestamp_type: :utc_datetime, binary_id: true]

# Configure the endpoint
config :blitz_chat, BlitzChatWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: BlitzChatWeb.ErrorHTML, json: BlitzChatWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: BlitzChat.PubSub,
  live_view: [signing_salt: "8nY35xNH"]

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  blitz_chat: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.12",
  blitz_chat: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Sentry configuration (capture activates when SENTRY_DSN is configured at runtime)
config :sentry,
  dsn: nil,
  environment_name: Mix.env()

config :petal_components,
       :error_translator_function,
       {BlitzChatWeb.CoreComponents, :translate_error}

config :blitz_chat, Oban,
  repo: BlitzChat.Repo,
  queues: [default: 10, notifications: 10],
  plugins: [Oban.Plugins.Pruner],
  notifier: Oban.Notifiers.PG

config :blitz_chat, BlitzChat.Mailer, adapter: Swoosh.Adapters.Local
config :swoosh, :api_client, Swoosh.ApiClient.Req

config :ex_aws, http_client: ExAws.Request.Req

# Trust reverse-proxy forwarding headers only when explicitly enabled (e.g. behind Caddy)
config :blitz_chat, :trust_proxy_headers, false

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
