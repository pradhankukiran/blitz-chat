defmodule BlitzChatWeb.LobbyLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.Chat

  @impl true
  def mount(_params, _session, socket) do
    rooms = Chat.list_rooms()

    if connected?(socket) do
      Phoenix.PubSub.subscribe(BlitzChat.PubSub, "lobby")
      Enum.each(rooms, &subscribe_presence/1)
    end

    {:ok,
     socket
     |> assign(:page_title, "Lobby")
     |> assign(:presence_version, 0)
     |> stream(:rooms, rooms)}
  end

  @impl true
  def handle_event("create_room", %{"name" => name} = params, socket) when is_binary(name) do
    description =
      case Map.get(params, "description") do
        value when is_binary(value) -> value
        _ -> ""
      end

    case BlitzChatWeb.Plugs.RateLimit.check(
           "lv_create_room",
           socket.assigns.current_user.id,
           5,
           60_000
         ) do
      {:deny, _} ->
        {:noreply, put_flash(socket, :error, "You're creating rooms too fast")}

      {:allow, _} ->
        case Chat.create_room(
               %{name: name, description: description},
               socket.assigns.current_user.id
             ) do
          {:ok, room} ->
            Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_created, room})
            {:noreply, push_navigate(socket, to: ~p"/rooms/#{room.slug}")}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Could not create room")}
        end
    end
  end

  def handle_event("create_room", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info({:room_created, room}, socket) do
    subscribe_presence(room)
    {:noreply, stream_insert(socket, :rooms, room)}
  end

  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    {:noreply, assign(socket, :presence_version, socket.assigns.presence_version + 1)}
  end

  defp subscribe_presence(room) do
    Phoenix.PubSub.subscribe(BlitzChat.PubSub, presence_topic(room.id))
  end

  defp presence_topic(room_id), do: "room_presence:#{room_id}"

  defp active_member_count(room_id) do
    BlitzChatWeb.Presence.list(presence_topic(room_id)) |> map_size()
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h1 class="text-2xl font-bold text-gray-900">Rooms</h1>
            <p class="text-sm text-gray-500">Welcome, {@current_user.display_name}</p>
          </div>
          <div class="flex items-center gap-3">
            <a
              :if={@current_user.admin}
              href={~p"/admin"}
              class="btn btn-ghost btn-sm rounded-none text-gray-500"
            >
              Admin
            </a>
            <button
              class="btn btn-neutral btn-sm rounded-none"
              onclick="create_room_modal.showModal()"
            >
              New Room
            </button>
            <form action={~p"/logout"} method="post">
              <input type="hidden" name="_method" value="delete" />
              <input
                type="hidden"
                name="_csrf_token"
                value={Plug.CSRFProtection.get_csrf_token()}
              />
              <button type="submit" class="btn btn-ghost btn-sm rounded-none text-gray-500">
                Log out
              </button>
            </form>
          </div>
        </div>

        <div
          class="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-4"
          id="rooms"
          phx-update="stream"
          data-presence-version={@presence_version}
        >
          <div :for={{dom_id, room} <- @streams.rooms} id={dom_id}>
            <.link
              navigate={~p"/rooms/#{room.slug}"}
              class="block border border-gray-200 p-4 hover:border-gray-400 transition-colors"
            >
              <h3 class="font-semibold text-gray-900">{room.name}</h3>
              <p class="text-sm text-gray-500 mt-1 line-clamp-2">{room.description}</p>
              <div class="flex items-center gap-2 mt-3 text-xs text-gray-400">
                <span class="inline-block w-2 h-2 bg-green-500 rounded-full"></span>
                <span>{active_member_count(room.id)} online</span>
              </div>
            </.link>
          </div>
        </div>

        <dialog id="create_room_modal" class="modal">
          <div class="modal-box rounded-none border border-gray-200">
            <h3 class="text-lg font-bold text-gray-900">Create Room</h3>
            <form phx-submit="create_room" id="create-room-form" class="space-y-4 mt-4">
              <div>
                <label class="block text-sm font-medium text-gray-700 mb-1">Room Name</label>
                <input
                  type="text"
                  name="name"
                  required
                  maxlength="100"
                  class="input input-bordered w-full rounded-none"
                  placeholder="Engineering"
                />
              </div>
              <div>
                <label class="block text-sm font-medium text-gray-700 mb-1">Description</label>
                <textarea
                  name="description"
                  rows="2"
                  class="textarea textarea-bordered w-full rounded-none"
                  placeholder="What's this room about?"
                ></textarea>
              </div>
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  class="btn btn-ghost btn-sm rounded-none"
                  onclick="create_room_modal.close()"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="btn btn-neutral btn-sm rounded-none"
                  onclick="create_room_modal.close()"
                >
                  Create
                </button>
              </div>
            </form>
          </div>
          <form method="dialog" class="modal-backdrop"><button>close</button></form>
        </dialog>
      </div>
    </Layouts.app>
    """
  end
end
