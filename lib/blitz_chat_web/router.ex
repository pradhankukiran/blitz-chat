defmodule BlitzChatWeb.Router do
  use BlitzChatWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {BlitzChatWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug BlitzChatWeb.Plugs.SecurityHeaders
    plug BlitzChatWeb.Plugs.SetCurrentUser
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug OpenApiSpex.Plug.PutApiSpec, module: BlitzChatWeb.ApiSpec
  end

  # Health endpoints (no pipeline — deliberate minimal overhead)
  get "/health", BlitzChatWeb.HealthController, :live
  get "/ready", BlitzChatWeb.HealthController, :ready

  # Prometheus scrape endpoint. In production require METRICS_TOKEN
  # (Authorization: Bearer … or x-metrics-token header).
  pipeline :metrics do
    plug BlitzChatWeb.Plugs.MetricsAuth
  end

  scope "/" do
    pipe_through :metrics
    get "/metrics", BlitzChatWeb.MetricsController, :scrape
  end

  pipeline :api_auth do
    plug :accepts, ["json"]
    plug OpenApiSpex.Plug.PutApiSpec, module: BlitzChatWeb.ApiSpec
    plug BlitzChatWeb.Plugs.ApiKeyAuth, scope: :read
  end

  pipeline :api_auth_write do
    plug :accepts, ["json"]
    plug OpenApiSpex.Plug.PutApiSpec, module: BlitzChatWeb.ApiSpec
    plug BlitzChatWeb.Plugs.ApiKeyAuth, scope: :write
  end

  scope "/", BlitzChatWeb do
    pipe_through :browser

    live_session :default, on_mount: BlitzChatWeb.LiveAuth do
      live "/", LobbyLive, :index
      live "/rooms/:slug", RoomLive, :show
      live "/settings/api-keys", ApiKeysLive, :index
      live "/settings/workspace", WorkspaceLive, :index
    end

    live_session :admin,
      on_mount: [BlitzChatWeb.LiveAuth, {BlitzChatWeb.LiveAuth, :ensure_admin}] do
      live "/admin", AdminDashboardLive, :index
    end

    get "/login", SessionController, :new
    post "/login", SessionController, :create
    get "/register", SessionController, :new_register
    post "/register", SessionController, :create_register
    get "/admin/login", SessionController, :new_admin
    post "/admin/login", SessionController, :create_admin
    delete "/logout", SessionController, :delete
  end

  # REST API (versioned) — read endpoints
  scope "/api/v1", BlitzChatWeb.Api do
    pipe_through :api_auth

    resources "/rooms", RoomController, only: [:index, :show]
    get "/rooms/:room_id/stats", RoomController, :stats
    get "/rooms/:room_id/messages", MessageController, :index
    get "/rooms/:room_id/messages/search", MessageController, :search
  end

  # REST API (versioned) — write endpoints
  scope "/api/v1", BlitzChatWeb.Api do
    pipe_through :api_auth_write

    post "/rooms", RoomController, :create
    put "/rooms/:id", RoomController, :update
    patch "/rooms/:id", RoomController, :update
    post "/rooms/:id/archive", RoomController, :archive
    delete "/rooms/:id", RoomController, :delete
    post "/rooms/:room_id/messages", MessageController, :create
    put "/rooms/:room_id/messages/:id", MessageController, :update
    patch "/rooms/:room_id/messages/:id", MessageController, :update
    delete "/rooms/:room_id/messages/:id", MessageController, :delete
  end

  # OpenAPI spec and Swagger UI (gated; enable in non-prod via :expose_swagger config)
  if Application.compile_env(:blitz_chat, :expose_swagger, true) do
    scope "/api" do
      pipe_through :api
      get "/openapi", OpenApiSpex.Plug.RenderSpec, []
    end

    scope "/swaggerui" do
      pipe_through :browser

      get "/", OpenApiSpex.Plug.SwaggerUI,
        path: "/api/openapi",
        csp_nonce_assign_key: %{script: :script_src_nonce, style: :style_src_nonce}
    end
  end

  # LiveDashboard — admin-gated in every environment
  import Phoenix.LiveDashboard.Router

  scope "/" do
    pipe_through :browser

    live_dashboard "/admin/metrics",
      metrics: BlitzChatWeb.Telemetry,
      on_mount: [BlitzChatWeb.LiveAuth, {BlitzChatWeb.LiveAuth, :ensure_admin}],
      csp_nonce_assign_key: %{script: :script_src_nonce, style: :style_src_nonce}
  end
end
