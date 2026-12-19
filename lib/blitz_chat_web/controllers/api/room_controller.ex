defmodule BlitzChatWeb.Api.RoomController do
  use BlitzChatWeb, :controller
  use OpenApiSpex.ControllerSpecs

  alias BlitzChat.{Accounts, Chat}
  alias BlitzChat.Chat.RoomSupervisor

  action_fallback BlitzChatWeb.Api.FallbackController

  plug BlitzChatWeb.Plugs.RateLimit,
       [bucket: "api_room_create", limit: 10, window_ms: 60_000]
       when action == :create

  tags(["Rooms"])
  security([%{"bearer" => []}])

  operation(:index,
    summary: "List all rooms",
    responses: [ok: {"Room list", "application/json", BlitzChatWeb.Schemas.RoomListResponse}]
  )

  def index(conn, params) do
    with {:ok, opts} <- paginate_opts(params) do
      rooms = Chat.list_rooms(opts)
      json(conn, %{data: Enum.map(rooms, &room_json/1)})
    end
  end

  operation(:show,
    summary: "Get a room",
    parameters: [id: [in: :path, type: :string, required: true]],
    responses: [
      ok: {"Room", "application/json", BlitzChatWeb.Schemas.RoomResponse},
      not_found: {"Error", "application/json", nil}
    ]
  )

  def show(conn, %{"id" => id}) do
    case Chat.get_room(id) do
      nil -> {:error, :not_found}
      room -> json(conn, %{data: room_json(room)})
    end
  end

  operation(:create,
    summary: "Create a room",
    request_body: {"Room params", "application/json", BlitzChatWeb.Schemas.RoomRequest},
    responses: [
      created: {"Room", "application/json", BlitzChatWeb.Schemas.RoomResponse},
      forbidden: {"Error", "application/json", nil},
      unprocessable_entity: {"Error", "application/json", nil}
    ]
  )

  def create(conn, params) do
    with user_id when not is_nil(user_id) <- conn.assigns.api_key.user_id,
         {:ok, room} <- Chat.create_room(params, user_id) do
      Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_created, room})

      conn
      |> put_status(:created)
      |> json(%{data: room_json(room)})
    else
      nil -> {:error, :forbidden}
      {:error, _} = err -> err
    end
  end

  operation(:stats,
    summary: "Get live room stats",
    parameters: [room_id: [in: :path, type: :string, required: true]],
    responses: [
      ok: {"Stats", "application/json", BlitzChatWeb.Schemas.StatsResponse},
      not_found: {"Error", "application/json", nil}
    ]
  )

  def stats(conn, %{"room_id" => room_id}) do
    with user_id when not is_nil(user_id) <- conn.assigns.api_key.user_id,
         {:ok, room} <- fetch_room(room_id),
         :ok <- Chat.ensure_can_read_room(room, user_id),
         {:ok, _pid} <- RoomSupervisor.ensure_room_started(room.id) do
      stats = Chat.RoomServer.get_stats(room.id)
      json(conn, %{data: stats})
    else
      nil -> {:error, :forbidden}
      {:error, _} = err -> err
    end
  end

  operation(:update,
    summary: "Update a room",
    parameters: [id: [in: :path, type: :string, required: true]],
    request_body: {"Room params", "application/json", BlitzChatWeb.Schemas.RoomRequest},
    responses: [
      ok: {"Room", "application/json", BlitzChatWeb.Schemas.RoomResponse},
      forbidden: {"Error", "application/json", nil},
      not_found: {"Error", "application/json", nil},
      unprocessable_entity: {"Error", "application/json", nil}
    ]
  )

  def update(conn, %{"id" => id} = params) do
    with user_id when not is_nil(user_id) <- conn.assigns.api_key.user_id,
         {:ok, room} <- fetch_room(id),
         :ok <- authorize_room(room, user_id),
         {:ok, updated} <- Chat.update_room(room, params) do
      Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_updated, updated})
      json(conn, %{data: room_json(updated)})
    else
      nil -> {:error, :forbidden}
      {:error, _} = err -> err
    end
  end

  operation(:archive,
    summary: "Archive a room",
    parameters: [id: [in: :path, type: :string, required: true]],
    responses: [
      ok: {"Room", "application/json", BlitzChatWeb.Schemas.RoomResponse},
      forbidden: {"Error", "application/json", nil},
      not_found: {"Error", "application/json", nil}
    ]
  )

  def archive(conn, %{"id" => id}) do
    with user_id when not is_nil(user_id) <- conn.assigns.api_key.user_id,
         {:ok, room} <- fetch_room(id),
         :ok <- authorize_room(room, user_id),
         {:ok, updated} <- Chat.archive_room(room) do
      RoomSupervisor.stop_room(updated.id)
      Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_removed, updated.id})
      json(conn, %{data: room_json(updated)})
    else
      nil -> {:error, :forbidden}
      {:error, _} = err -> err
    end
  end

  operation(:delete,
    summary: "Delete a room",
    parameters: [id: [in: :path, type: :string, required: true]],
    responses: [
      no_content: {"No Content", "application/json", nil},
      forbidden: {"Error", "application/json", nil},
      not_found: {"Error", "application/json", nil}
    ]
  )

  def delete(conn, %{"id" => id}) do
    with user_id when not is_nil(user_id) <- conn.assigns.api_key.user_id,
         {:ok, room} <- fetch_room(id),
         :ok <- authorize_room(room, user_id),
         {:ok, deleted} <- Chat.delete_room(room) do
      RoomSupervisor.stop_room(deleted.id)
      Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_removed, deleted.id})
      send_resp(conn, :no_content, "")
    else
      nil -> {:error, :forbidden}
      {:error, _} = err -> err
    end
  end

  defp authorize_room(room, user_id) do
    user = Accounts.get_user(user_id)

    if room.created_by == user_id or (user && user.admin) do
      :ok
    else
      {:error, :forbidden}
    end
  end

  defp fetch_room(id) do
    case Chat.get_room(id) do
      nil -> {:error, :not_found}
      room -> {:ok, room}
    end
  end

  defp room_json(room) do
    %{
      id: room.id,
      name: room.name,
      slug: room.slug,
      description: room.description,
      max_members: room.max_members,
      is_archived: room.is_archived,
      inserted_at: room.inserted_at
    }
  end

  defp paginate_opts(params) do
    with {:ok, limit} <- parse_int(params, "limit", 50, 1, 100),
         {:ok, offset} <- parse_int(params, "offset", 0, 0, 1_000_000) do
      {:ok, [limit: limit, offset: offset]}
    end
  end

  defp parse_int(params, key, default, min, max) do
    case Map.get(params, key) do
      nil ->
        {:ok, default}

      val when is_integer(val) ->
        {:ok, val |> max(min) |> min(max)}

      val when is_binary(val) ->
        case Integer.parse(val) do
          {n, ""} -> {:ok, n |> max(min) |> min(max)}
          _ -> {:error, :invalid_params}
        end

      _ ->
        {:error, :invalid_params}
    end
  end
end
