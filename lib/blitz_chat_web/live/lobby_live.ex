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

  def handle_event("open_profile_modal", _params, socket) do
    {:noreply, assign(socket, :profile_modal_open, true)}
  end

  def handle_event("close_modal", _params, socket) do
    {:noreply,
     assign(socket,
       create_room_modal_open: false,
       profile_modal_open: false
     )}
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
            _ = BlitzChat.Notifications.enqueue_room_created(room)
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

  def handle_info({:room_updated, room}, socket) do
    card = Chat.room_card(room, Chat.room_stats(room.id))
    {:noreply, stream_insert(socket, :rooms, card)}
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
            <div>
              <.h1 no_margin class="tracking-tight">BlitzChat</.h1>
              <.text_muted class="text-sm">
                Real-time conversations, powered by BEAM
              </.text_muted>
            </div>
          </div>
          <div class="flex flex-wrap items-center gap-2">
            <.button
              link_type="live_redirect"
              to={~p"/settings/api-keys"}
              variant="ghost"
              color="gray"
              size="sm"
            >
              API keys
            </.button>
            <.button
              link_type="live_redirect"
              to={~p"/settings/workspace"}
              variant="ghost"
              color="gray"
              size="sm"
            >
              Workspace
            </.button>
            <.button
              :if={@current_user.admin}
              link_type="live_redirect"
              to={~p"/admin"}
              variant="ghost"
              color="gray"
              size="sm"
            >
              Admin
            </.button>
            <.button
              type="button"
              variant="ghost"
              color="gray"
              size="sm"
              class="gap-2 py-1"
              phx-click="open_profile_modal"
            >
              <.avatar name={@current_user.display_name} size="xs" random_color />
              <span>{@current_user.display_name}</span>
            </.button>
            <.button
              id="new-room-button"
              type="button"
              size="sm"
              phx-click="open_create_room_modal"
            >
              New Room
            </.button>
          </div>
        </header>

        <div
          x-data="{ show: true }"
          x-show="show"
          class="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-info-200 bg-info-50 px-4 py-3 text-sm text-info-900"
        >
          <p>
            Tip: click your name in the header to change your display name, or create a room
            to start a conversation.
          </p>
          <button
            type="button"
            class="rounded-md px-2 py-1 text-xs font-medium text-info-800 hover:bg-info-100"
            x-on:click="show = false"
          >
            Dismiss
          </button>
        </div>

        <section class="grid gap-3 sm:grid-cols-3">
          <.card>
            <div class="p-4">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">Rooms</p>
              <p class="mt-1 text-2xl font-bold text-gray-900">{@room_count}</p>
            </div>
          </.card>
          <.card>
            <div class="p-4">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
                Messages
              </p>
              <p class="mt-1 text-2xl font-bold text-gray-900">{@total_messages}</p>
            </div>
          </.card>
          <.card>
            <div class="p-4">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
                Online now
              </p>
              <p class="mt-1 flex items-center gap-2 text-2xl font-bold text-gray-900">
                <span class="inline-block size-2.5 rounded-full bg-success-500"></span>
                {total_online(@room_ids)}
              </p>
            </div>
          </.card>
        </section>

        <div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
          <section class="space-y-3">
            <div class="flex items-center justify-between">
              <.h2 no_margin>Rooms</.h2>
              <span class="text-xs text-gray-400">{@room_count} active</span>
            </div>

            <.empty
              :if={@room_count == 0}
              id="empty-lobby"
              variant="dashed"
              title="No rooms yet"
              description="Create the first room and start the conversation."
            >
              <:actions>
                <.button
                  type="button"
                  size="sm"
                  phx-click="open_create_room_modal"
                >
                  Create the first room
                </.button>
              </:actions>
            </.empty>

            <div
              class="grid gap-3 sm:grid-cols-2"
              id="rooms"
              phx-update="stream"
              data-presence-version={@presence_version}
            >
              <div :for={{dom_id, room} <- @streams.rooms} id={dom_id}>
                <.card class="h-full transition hover:shadow-md">
                  <.a
                    to={~p"/rooms/#{room.slug}"}
                    link_type="live_redirect"
                    class="block h-full"
                  >
                    <.card_header title={room.name}>
                      <:action>
                        <.badge color="gray" variant="light" size="sm">
                          {room.message_count} msg
                        </.badge>
                      </:action>
                    </.card_header>
                    <.card_content>
                      <p class="line-clamp-2 min-h-[2.5rem] text-sm text-gray-500">
                        {room.description || "No description yet"}
                      </p>
                    </.card_content>
                    <.card_footer>
                      <div class="flex items-center justify-between gap-2 text-xs text-gray-400">
                        <.badge color="success" variant="soft" size="xs" dot>
                          {active_member_count(room.id)} online
                        </.badge>
                        <span>{format_relative(room.last_message_at)}</span>
                      </div>
                    </.card_footer>
                  </.a>
                </.card>
              </div>
            </div>
          </section>

          <aside class="space-y-3">
            <.h2 no_margin>Recent messages</.h2>
            <.card>
              <div class="p-4">
                <.p :if={@recent_messages == []} class="py-6 text-center text-sm text-gray-400">
                  Quiet in here. Be the first to say hello.
                </.p>
                <ul :if={@recent_messages != []} class="space-y-4">
                  <li :for={message <- @recent_messages} class="flex gap-3">
                    <.avatar name={message.user.display_name} size="sm" random_color />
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
                        <.a
                          to={~p"/rooms/#{message.room.slug}"}
                          link_type="live_redirect"
                          class="hover:text-gray-700 hover:underline"
                        >
                          {message.room.name}
                        </.a>
                      </p>
                    </div>
                  </li>
                </ul>
              </div>
            </.card>
          </aside>
        </div>

        <.modal
          :if={@create_room_modal_open}
          id="create_room_modal"
          title="Create Room"
        >
          <form phx-submit="create_room" id="create-room-form" class="space-y-4">
            <.field
              name="name"
              id="room-name"
              label="Room Name"
              required
              placeholder="Engineering"
            />
            <.field
              type="textarea"
              name="description"
              id="room-desc"
              label="Description"
              rows="2"
              placeholder="What's this room about?"
            />
            <div class="flex justify-end gap-2">
              <.button
                type="button"
                variant="ghost"
                color="gray"
                size="sm"
                phx-click="close_modal"
              >
                Cancel
              </.button>
              <.button type="submit" size="sm" phx-disable-with="Creating...">
                Create
              </.button>
            </div>
          </form>
        </.modal>

        <.modal :if={@profile_modal_open} id="profile_modal" title="Your profile">
          <p class="mb-4 text-sm text-gray-500">
            This is how you appear to other people in chat.
          </p>
          <form
            phx-submit="update_display_name"
            id="profile-form"
            class="space-y-4"
          >
            <.field
              name="display_name"
              id="display-name"
              label="Display Name"
              value={@current_user.display_name}
              required
              maxlength="100"
            />
            <div class="flex justify-end gap-2">
              <.button
                type="button"
                variant="ghost"
                color="gray"
                size="sm"
                phx-click="close_modal"
              >
                Cancel
              </.button>
              <.button type="submit" size="sm" phx-disable-with="Saving...">
                Save
              </.button>
            </div>
          </form>
        </.modal>
      </div>
    </Layouts.app>
    """
  end
end
