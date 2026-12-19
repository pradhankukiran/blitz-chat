defmodule BlitzChat.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children =
      [
        BlitzChat.RateLimiter,
        BlitzChatWeb.Telemetry,
        BlitzChat.Repo,
        {Oban, Application.fetch_env!(:blitz_chat, Oban)},
        {Cluster.Supervisor, [cluster_topologies(), [name: BlitzChat.ClusterSupervisor]]},
        pubsub_child(),
        {Task.Supervisor, name: BlitzChat.TaskSupervisor},
        {Registry, keys: :unique, name: BlitzChat.RoomRegistry},
        {DynamicSupervisor, name: BlitzChat.Chat.RoomSupervisor, strategy: :one_for_one},
        BlitzChatWeb.Presence,
        BlitzChatWeb.Endpoint
      ] ++ push_children()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: BlitzChat.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp pubsub_child do
    case System.get_env("REDIS_URL") do
      url when is_binary(url) and url != "" ->
        {Phoenix.PubSub,
         name: BlitzChat.PubSub,
         adapter: Phoenix.PubSub.Redis,
         redis_opts: url,
         node_name: System.get_env("NODE_NAME") || "blitz_chat_#{:erlang.phash2(make_ref())}"}

      _ ->
        {Phoenix.PubSub, name: BlitzChat.PubSub}
    end
  end

  defp cluster_topologies do
    query =
      System.get_env("CLUSTER_DNS_QUERY") || Application.get_env(:blitz_chat, :dns_cluster_query)

    cond do
      is_binary(query) and query != "" ->
        [
          %{
            strategy: Cluster.Strategy.DNSPoll,
            config: [query: query, node_basename: "blitz_chat"]
          }
        ]

      System.get_env("CLUSTER_STRATEGY") == "gossip" ->
        [
          %{
            strategy: Cluster.Strategy.Gossip,
            config: [port: String.to_integer(System.get_env("CLUSTER_GOSSIP_PORT", "45892"))]
          }
        ]

      true ->
        []
    end
  end

  defp push_children do
    with project_id when is_binary(project_id) and project_id != "" <-
           System.get_env("FCM_PROJECT_ID"),
         json when is_binary(json) and json != "" <- System.get_env("FCM_SERVICE_ACCOUNT_JSON"),
         {:ok, credentials} <- Jason.decode(json) do
      [
        {Goth, [name: BlitzChat.PushAuth, source: {:service_account, credentials, []}]},
        {BlitzChat.Push, [adapter: Pigeon.FCM, auth: BlitzChat.PushAuth, project_id: project_id]}
      ]
    else
      _ -> []
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    BlitzChatWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
