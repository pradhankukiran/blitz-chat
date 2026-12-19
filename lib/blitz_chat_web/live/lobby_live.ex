defmodule BlitzChatWeb.LobbyLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.{Accounts, Chat}

  @impl true
  def mount(_params, _session, socket) do
    rooms = Chat.list_rooms_with_stats()
    recent_messages = Chat.list_recent_messages(5)

    if connected?(socket) do
      Phoenix.PubSub.subscribe(BlitzChat.PubSub, "lobby")
      Enum.each(rooms, &subscribe_presence/1)
    end

    {:ok,
     socket
     |> assign(:page_title, "Lobby")
     |> assign(:presence_version, 0)
     |> assign(:create_room_modal_open, false)
     |> assign(:profile_modal_open, false)
     |> assign(:room_count, length(rooms))
     |> assign(:room_ids, Enum.map(rooms, & &1.id))
     |> assign(:total_messages, Chat.message_count())
     |> assign(:recent_messages, recent_messages)
     |> stream(:rooms, rooms)}
  end

  @impl true
  def handle_event("open_create_room_modal", _params, socket) do
    {:noreply, assign(socket, :create_room_modal_open, true)}
  end

  def handle_event("close_create_room_modal", _params, socket) do
    {:noreply, assign(socket, :create_room_modal_open, false)}
  end

  def handle_event("open_profile_modal", _params, socket) do
    {:noreply, assign(socket, :profile_modal_open, true)}
  end

  def handle_event("close_profile_modal", _params, socket) do
    {:noreply, assign(socket, :profile_modal_open, false)}
  end

  def handle_event("update_display_name", %{"display_name" => display_name}, socket)
      when is_binary(display_name) do
    display_name = String.trim(display_name)

    cond do
      display_name == "" ->
        {:noreply, put_flash(socket, :error, "Display name cannot be empty")}

      true ->
        case Accounts.update_display_name(socket.assigns.current_user, display_name) do
          {:ok, user} ->
            {:noreply,
             socket
             |> assign(:current_user, user)
             |> assign(:profile_modal_open, false)
             |> put_flash(:info, "Display name updated")}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Could not update display name")}
        end
    end
  end

  def handle_event("update_display_name", _params, socket), do: {:noreply, socket}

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
    card = Chat.room_card(room)

    {:noreply,
     socket
     |> assign(:room_count, socket.assigns.room_count + 1)
     |> assign(:room_ids, [room.id | socket.assigns.room_ids])
     |> stream_insert(:rooms, card)}
  end

  def handle_info({:room_removed, room_id}, socket) do
    {:noreply,
     socket
     |> assign(:room_count, max(socket.assigns.room_count - 1, 0))
     |> assign(:room_ids, List.delete(socket.assigns.room_ids, room_id))
     |> stream_delete(:rooms, %{id: room_id})}
  end

  def handle_info({:room_message, %BlitzChat.Chat.Message{} = message}, socket) do
    case Chat.get_room(message.room_id) do
      %{is_archived: false} = room ->
        stats = Chat.room_stats(room.id)
        card = Chat.room_card(room, stats)
        message = %{message | room: room}

        recent =
          [message | Enum.reject(socket.assigns.recent_messages, &(&1.id == message.id))]
          |> Enum.take(5)

        room_ids =
          if room.id in socket.assigns.room_ids,
            do: socket.assigns.room_ids,
            else: [room.id | socket.assigns.room_ids]

        {:noreply,
         socket
         |> assign(:recent_messages, recent)
         |> assign(:room_ids, room_ids)
         |> assign(:total_messages, socket.assigns.total_messages + 1)
         |> stream_insert(:rooms, card)}

      _ ->
        {:noreply, socket}
    end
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

  defp total_online(room_ids) do
    Enum.reduce(room_ids, 0, &(&1 |> active_member_count() |> Kernel.+(&2)))
  end

  defp format_relative(nil), do: "No messages yet"

  defp format_relative(%DateTime{} = datetime) do
    diff = max(DateTime.diff(DateTime.utc_now(), datetime, :second), 0)

    cond do
      diff < 60 -> "just now"
      diff < 3600 -> "#{div(diff, 60)}m ago"
      diff < 86_400 -> "#{div(diff, 3600)}h ago"
      true -> "#{div(diff, 86_400)}d ago"
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-8">
        <header class="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
          <div class="flex items-center gap-3">
            <div class="flex size-11 items-center justify-center rounded-xl bg-neutral-900 text-lg font-black text-white">
              B
            </div>
            <div>
              <h1 class="text-2xl font-bold tracking-tight text-gray-900">BlitzChat</h1>
              <p class="text-sm text-gray-500">Real-time conversations, powered by BEAM</p>
            </div>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <.link
              navigate={~p"/settings/api-keys"}
              class="btn btn-ghost btn-sm"
            >
              API keys
            </.link>
            <.link
              :if={@current_user.admin}
              navigate={~p"/admin"}
              class="btn btn-ghost btn-sm"
            >
              Admin
            </.link>
            <button
              type="button"
              class="btn btn-ghost btn-sm gap-2"
              phx-click="open_profile_modal"
            >
              <.avatar user={@current_user} size="size-6 text-[10px]" />
              <span>{@current_user.display_name}</span>
            </button>
            <button
              id="new-room-button"
              type="button"
              class="btn btn-neutral btn-sm"
              phx-click="open_create_room_modal"
            >
              New Room
            </button>
          </div>
        </header>

        <section class="grid gap-3 sm:grid-cols-3">
          <div class="rounded-xl border border-gray-200 bg-white p-4">
            <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">Rooms</p>
            <p class="mt-1 text-2xl font-bold text-gray-900">{@room_count}</p>
          </div>
          <div class="rounded-xl border border-gray-200 bg-white p-4">
            <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
              Messages
            </p>
            <p class="mt-1 text-2xl font-bold text-gray-900">{@total_messages}</p>
          </div>
          <div class="rounded-xl border border-gray-200 bg-white p-4">
            <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
              Online now
            </p>
            <p class="mt-1 flex items-center gap-2 text-2xl font-bold text-gray-900">
              <span class="inline-block size-2.5 rounded-full bg-emerald-500"></span>
              {total_online(@room_ids)}
            </p>
          </div>
        </section>

        <div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
          <section class="space-y-3">
            <div class="flex items-center justify-between">
              <h2 class="text-lg font-semibold text-gray-900">Rooms</h2>
              <span class="text-xs text-gray-400">{@room_count} active</span>
            </div>

            <div
              :if={@room_count == 0}
              id="empty-lobby"
              class="flex flex-col items-center justify-center rounded-xl border border-dashed border-gray-300 bg-white px-6 py-14 text-center"
            >
              <p class="text-lg font-semibold text-gray-900">No rooms yet</p>
              <p class="mt-1 max-w-sm text-sm text-gray-500">
                Create the first room and start the conversation.
              </p>
              <button
                type="button"
                class="btn btn-neutral btn-sm mt-5"
                phx-click="open_create_room_modal"
              >
                Create the first room
              </button>
            </div>

            <div
              class="grid gap-3 sm:grid-cols-2"
              id="rooms"
              phx-update="stream"
              data-presence-version={@presence_version}
            >
              <div :for={{dom_id, room} <- @streams.rooms} id={dom_id}>
                <.link
                  navigate={~p"/rooms/#{room.slug}"}
                  class="group flex h-full flex-col rounded-xl border border-gray-200 bg-white p-4 transition hover:border-gray-400 hover:shadow-sm"
                >
                  <div class="flex items-start justify-between gap-3">
                    <h3 class="font-semibold text-gray-900 group-hover:text-gray-700">
                      {room.name}
                    </h3>
                    <span class="badge badge-ghost badge-sm shrink-0">
                      {room.message_count} msg
                    </span>
                  </div>
                  <p class="mt-1 line-clamp-2 min-h-[2.5rem] text-sm text-gray-500">
                    {room.description || "No description yet"}
                  </p>
                  <div class="mt-4 flex items-center justify-between gap-2 border-t border-gray-100 pt-3 text-xs text-gray-400">
                    <span class="flex items-center gap-1.5">
                      <span class="inline-block size-2 rounded-full bg-emerald-500"></span>
                      {active_member_count(room.id)} online
                    </span>
                    <span>{format_relative(room.last_message_at)}</span>
                  </div>
                </.link>
              </div>
            </div>
          </section>

          <aside class="space-y-3">
            <h2 class="text-lg font-semibold text-gray-900">Recent messages</h2>
            <div class="rounded-xl border border-gray-200 bg-white p-4">
              <p :if={@recent_messages == []} class="py-6 text-center text-sm text-gray-400">
                Quiet in here. Be the first to say hello.
              </p>
              <ul :if={@recent_messages != []} class="space-y-4">
                <li :for={message <- @recent_messages} class="flex gap-3">
                  <.avatar user={message.user} size="size-8 text-[10px]" />
                  <div class="min-w-0 flex-1">
                    <div class="flex items-baseline justify-between gap-2">
                      <p class="truncate text-sm font-medium text-gray-900">
                        {message.user.display_name}
                      </p>
                      <span class="shrink-0 text-[11px] text-gray-400">
                        {format_relative(message.inserted_at)}
                      </span>
                    </div>
                    <p class="truncate text-sm text-gray-600">{message.body}</p>
                    <p class="mt-0.5 text-xs text-gray-400">
                      in
                      <.link
                        navigate={~p"/rooms/#{message.room.slug}"}
                        class="hover:text-gray-700 hover:underline"
                      >
                        {message.room.name}
                      </.link>
                    </p>
                  </div>
                </li>
              </ul>
            </div>
          </aside>
        </div>

        <dialog
          id="create_room_modal"
          class={["modal", @create_room_modal_open && "modal-open"]}
        >
          <div class="modal-box rounded-xl border border-gray-200">
            <h3 class="text-lg font-bold text-gray-900">Create Room</h3>
            <form phx-submit="create_room" id="create-room-form" class="mt-4 space-y-4">
              <div>
                <label class="mb-1 block text-sm font-medium text-gray-700" for="room-name">
                  Room Name
                </label>
                <input
                  id="room-name"
                  type="text"
                  name="name"
                  required
                  maxlength="100"
                  class="input input-bordered w-full"
                  placeholder="Engineering"
                />
              </div>
              <div>
                <label class="mb-1 block text-sm font-medium text-gray-700" for="room-desc">
                  Description
                </label>
                <textarea
                  id="room-desc"
                  name="description"
                  rows="2"
                  class="textarea textarea-bordered w-full"
                  placeholder="What's this room about?"
                ></textarea>
              </div>
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  class="btn btn-ghost btn-sm"
                  phx-click="close_create_room_modal"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="btn btn-neutral btn-sm"
                  phx-disable-with="Creating..."
                >
                  Create
                </button>
              </div>
            </form>
          </div>
          <form class="modal-backdrop" phx-submit="close_create_room_modal">
            <button type="submit">close</button>
          </form>
        </dialog>

        <dialog
          id="profile_modal"
          class={["modal", @profile_modal_open && "modal-open"]}
        >
          <div class="modal-box rounded-xl border border-gray-200">
            <h3 class="text-lg font-bold text-gray-900">Your profile</h3>
            <p class="mt-1 text-sm text-gray-500">
              This is how you appear to other people in chat.
            </p>
            <form phx-submit="update_display_name" id="profile-form" class="mt-4 space-y-4">
              <div>
                <label class="mb-1 block text-sm font-medium text-gray-700" for="display-name">
                  Display Name
                </label>
                <input
                  id="display-name"
                  type="text"
                  name="display_name"
                  value={@current_user.display_name}
                  required
                  maxlength="100"
                  class="input input-bordered w-full"
                />
              </div>
              <div class="flex justify-end gap-2">
                <button
                  type="button"
                  class="btn btn-ghost btn-sm"
                  phx-click="close_profile_modal"
                >
                  Cancel
                </button>
                <button
                  type="submit"
                  class="btn btn-neutral btn-sm"
                  phx-disable-with="Saving..."
                >
                  Save
                </button>
              </div>
            </form>
          </div>
          <form class="modal-backdrop" phx-submit="close_profile_modal">
            <button type="submit">close</button>
          </form>
        </dialog>
      </div>
    </Layouts.app>
    """
  end
end
