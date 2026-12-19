import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :blitz_chat, BlitzChat.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  port: String.to_integer(System.get_env("PGPORT", "5432")),
  database: "blitz_chat_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :blitz_chat, BlitzChatWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "pt+Mt3fOjW908dpFKAzfkAaH2zEuf0mwu6H4Lu5XkOQpyk41AJuZ0wfWFOdIbRoJ",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Synchronous API key last_used_at touch to play nicely with the SQL sandbox
config :blitz_chat, :api_key_sync_touch, true

# Faster password hashing in tests
config :bcrypt_elixir, log_rounds: 4

config :blitz_chat, Oban,
  testing: :inline,
  queues: false,
  plugins: false

config :blitz_chat, BlitzChat.Mailer, adapter: Swoosh.Adapters.Test
