import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/blitz_chat start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :blitz_chat, BlitzChatWeb.Endpoint, server: true
end

config :blitz_chat, BlitzChatWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

if config_env() == :prod do
  config :blitz_chat,
         :trust_proxy_headers,
         System.get_env("TRUST_PROXY_HEADERS", "true") in ~w(true 1)

  config :ex_aws,
    access_key_id: System.get_env("AWS_ACCESS_KEY_ID"),
    secret_access_key: System.get_env("AWS_SECRET_ACCESS_KEY"),
    region: System.get_env("AWS_REGION", "us-east-1"),
    http_client: ExAws.Request.Req

  if endpoint = System.get_env("S3_ENDPOINT") do
    uri = URI.parse(endpoint)

    config :ex_aws, :s3,
      scheme: "#{uri.scheme || "https"}://",
      host: uri.host
  end

  if smtp_host = System.get_env("SMTP_HOST") do
    config :blitz_chat, BlitzChat.Mailer,
      adapter: Swoosh.Adapters.SMTP,
      relay: smtp_host,
      port: String.to_integer(System.get_env("SMTP_PORT", "587")),
      username: System.get_env("SMTP_USERNAME"),
      password: System.get_env("SMTP_PASSWORD"),
      ssl: System.get_env("SMTP_SSL", "false") == "true",
      tls: if(System.get_env("SMTP_TLS", "true") == "true", do: :always, else: :never),
      auth: :always,
      retries: 1
  end

  if dsn = System.get_env("SENTRY_DSN") do
    config :sentry,
      dsn: dsn,
      environment_name: :prod,
      enable_source_code_context: true,
      root_source_code_paths: [File.cwd!()],
      logs: [
        capture_log_messages: true,
        capture_level: :error
      ]
  end

  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  db_ssl = System.get_env("DATABASE_SSL", "true") == "true"

  ssl_opts =
    cond do
      not db_ssl ->
        false

      ca = System.get_env("DATABASE_SSL_CA") ->
        [verify: :verify_peer, cacertfile: ca]

      true ->
        # Verify against the system certificate store when no custom CA is given.
        [verify: :verify_peer, cacerts: :public_key.cacerts_get()]
    end

  config :blitz_chat, BlitzChat.Repo,
    ssl: ssl_opts,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: String.to_integer(System.get_env("POOL_COUNT") || "1"),
    socket_options: maybe_ipv6

  metrics_token =
    System.get_env("METRICS_TOKEN") ||
      raise """
      environment variable METRICS_TOKEN is missing.
      Generate one with: openssl rand -hex 32
      Prometheus scrapers must send Authorization: Bearer <token>
      or the x-metrics-token header.
      """

  config :blitz_chat, :metrics_token, metrics_token

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host =
    System.get_env("PHX_HOST") ||
      raise "environment variable PHX_HOST is missing (e.g. `example.com`)"

  config :blitz_chat, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :blitz_chat, BlitzChatWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [
      # Enable IPv6 and bind on all interfaces.
      # Set it to  {0, 0, 0, 0, 0, 0, 0, 1} for local network only access.
      # See the documentation on https://hexdocs.pm/bandit/Bandit.html#t:options/0
      # for details about using IPv6 vs IPv4 and loopback vs public addresses.
      ip: {0, 0, 0, 0, 0, 0, 0, 0}
    ],
    check_origin: ["https://" <> host],
    secret_key_base: secret_key_base

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :blitz_chat, BlitzChatWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://hexdocs.pm/plug/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :blitz_chat, BlitzChatWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.
end
