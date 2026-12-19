defmodule BlitzChatWeb.RoomLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.Chat
  alias BlitzChat.Chat.{Room, RoomSupervisor}
  alias BlitzChatWeb.Presence

  @impl true
  def mount(%{"slug" => slug}, _session, socket) do
    user = socket.assigns.current_user

    case Chat.get_room_by_slug(slug) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Room not found")
         |> push_navigate(to: ~p"/")}

      %Room{is_archived: true} ->
        {:ok,
         socket
         |> put_flash(:error, "This room is archived")
         |> push_navigate(to: ~p"/")}

      %Room{} = room ->
        case Chat.ensure_can_access_room(room, user.id) do
          :ok ->
            mount_room(socket, room, user)

          {:error, :room_full} ->
            {:ok,
             socket
             |> put_flash(:error, "This room is full")
             |> push_navigate(to: ~p"/")}

          {:error, :archived} ->
            {:ok,
             socket
             |> put_flash(:error, "This room is archived")
             |> push_navigate(to: ~p"/")}

          {:error, _} ->
            {:ok,
             socket
             |> put_flash(:error, "Could not join room")
             |> push_navigate(to: ~p"/")}
        end
    end
  end

  defp mount_room(socket, room, user) do
    topic = "room:#{room.id}"
    presence_topic = presence_topic(room.id)

    if connected?(socket) do
      RoomSupervisor.ensure_room_started(room.id)
      Phoenix.PubSub.subscribe(BlitzChat.PubSub, topic)
      Phoenix.PubSub.subscribe(BlitzChat.PubSub, presence_topic)

      Presence.track(self(), presence_topic, user.id, %{
        username: user.username,
        display_name: user.display_name,
        typing: false,
        joined_at: System.system_time(:second)
      })
    end

    messages = Chat.list_messages(room.id, limit: 50)
    presences = if connected?(socket), do: Presence.list(presence_topic), else: %{}

    oldest =
      case messages do
        [%{inserted_at: at} | _] -> at
        _ -> nil
      end

    {:ok,
     socket
     |> assign(:page_title, room.name)
     |> assign(:room, room)
     |> assign(:presences, presences)
     |> assign(:typing_users, [])
     |> assign(:is_typing, false)
     |> assign(:typing_timer, nil)
     |> assign(:oldest_message_at, oldest)
     |> assign(:has_more, length(messages) == 50)
     |> stream(:messages, messages), temporary_assigns: []}
  end

  @impl true
  def handle_event("send_message", %{"body" => body}, socket) when is_binary(body) do
    body = String.trim(body)

    cond do
      body == "" ->
        {:noreply, socket}

      match?(
        {:deny, _},
        BlitzChatWeb.Plugs.RateLimit.check(
          "lv_send_message",
          socket.assigns.current_user.id,
          30,
          10_000
        )
      ) ->
        {:noreply, put_flash(socket, :error, "You're sending messages too fast")}

      true ->
        case Chat.RoomServer.send_message(
               socket.assigns.room.id,
               socket.assigns.current_user.id,
               body
             ) do
          {:ok, _message} ->
            {:noreply, stop_typing(socket)}

          {:error, :body_too_long} ->
            {:noreply, put_flash(socket, :error, "Message too long (max 5000 chars)")}

          {:error, :empty_body} ->
            {:noreply, socket}

          {:error, :not_member} ->
            {:noreply, put_flash(socket, :error, "You are not a member of this room")}

          {:error, :room_unavailable} ->
            {:noreply, put_flash(socket, :error, "Room is temporarily unavailable")}

          {:error, _reason} ->
            {:noreply, put_flash(socket, :error, "Could not send message")}
        end
    end
  end

  def handle_event("send_message", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("typing", _params, socket) do
    case BlitzChatWeb.Plugs.RateLimit.check(
           "lv_typing",
           socket.assigns.current_user.id,
           60,
           10_000
         ) do
      {:allow, _} ->
        if timer = socket.assigns[:typing_timer], do: Process.cancel_timer(timer)
        timer = Process.send_after(self(), :clear_typing, 2000)
        socket = assign(socket, :typing_timer, timer)

        socket =
          if socket.assigns.is_typing do
            socket
          else
            update_typing(socket, true)
            assign(socket, :is_typing, true)
          end

        {:noreply, socket}

      {:deny, _} ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_event("load_more", _params, socket) do
    case socket.assigns[:oldest_message_at] do
      nil ->
        {:noreply, socket}

      before_ts ->
        older = Chat.list_messages(socket.assigns.room.id, limit: 50, before: before_ts)

        case older do
          [] ->
            {:noreply, assign(socket, :has_more, false)}

          [oldest | _] ->
            {:noreply,
             socket
             |> assign(:oldest_message_at, oldest.inserted_at)
             |> assign(:has_more, length(older) == 50)
             |> stream(:messages, older, at: 0)}
        end
    end
  end

  @impl true
  def handle_info({:new_message, %BlitzChat.Chat.Message{} = message}, socket) do
    {:noreply, stream_insert(socket, :messages, message, limit: -200)}
  end

  @impl true
  def handle_info(:clear_typing, socket) do
    {:noreply, stop_typing(socket)}
  end

  @impl true
  def handle_info(%Phoenix.Socket.Broadcast{event: "presence_diff"}, socket) do
    presences = Presence.list(presence_topic(socket.assigns.room.id))

    typing_users =
      presences
      |> Enum.flat_map(fn {_user_id, %{metas: metas}} ->
        Enum.filter(metas, & &1.typing)
        |> Enum.map(& &1.display_name)
      end)
      |> Enum.reject(&(&1 == socket.assigns.current_user.display_name))

    {:noreply, assign(socket, presences: presences, typing_users: typing_users)}
  end

  defp update_typing(socket, typing) do
    user = socket.assigns.current_user

    Presence.update(self(), presence_topic(socket.assigns.room.id), user.id, fn meta ->
      Map.put(meta, :typing, typing)
    end)
  end

  defp stop_typing(socket) do
    if timer = socket.assigns[:typing_timer], do: Process.cancel_timer(timer)
    if socket.assigns[:is_typing], do: update_typing(socket, false)

    socket
    |> assign(:is_typing, false)
    |> assign(:typing_timer, nil)
  end

  defp presence_topic(room_id), do: "room_presence:#{room_id}"

  defp presence_list(presences) do
    presences
    |> Enum.flat_map(fn {_user_id, %{metas: [meta | _]}} -> [meta] end)
    |> Enum.sort_by(& &1.display_name)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex h-screen bg-white" x-data="{ sidebarOpen: false }">
      <Layouts.flash_group flash={@flash} />

      <%!-- Sidebar --%>
      <div
        class="w-64 border-r border-gray-200 flex-col bg-white"
        x-bind:class="sidebarOpen ? 'flex fixed inset-y-0 left-0 z-40 shadow-xl md:static md:shadow-none' : 'hidden md:flex'"
      >
        <div class="p-4 border-b border-gray-200">
          <div class="flex items-center justify-between gap-2">
            <.link navigate={~p"/"} class="text-sm text-gray-500 hover:text-gray-700">
              &larr; Back to Lobby
            </.link>
            <button
              type="button"
              class="md:hidden text-gray-400 hover:text-gray-600"
              x-on:click="sidebarOpen = false"
              aria-label="Close sidebar"
            >
              &times;
            </button>
          </div>
          <h2 class="text-lg font-bold text-gray-900 mt-2">{@room.name}</h2>
          <p class="text-xs text-gray-500 mt-1">{@room.description}</p>
        </div>

        <div class="flex-1 overflow-y-auto p-4">
          <h3 class="text-xs font-semibold text-gray-400 uppercase tracking-wide mb-3">
            Online ({map_size(@presences)})
          </h3>
          <ul class="space-y-2">
            <li :for={user <- presence_list(@presences)} class="flex items-center gap-2 text-sm">
              <span class="w-2 h-2 bg-green-500 rounded-full flex-shrink-0"></span>
              <span class="text-gray-700 truncate">{user.display_name}</span>
              <span :if={user.typing} class="text-xs text-gray-400 italic ml-auto">typing...</span>
            </li>
          </ul>
        </div>

        <div class="p-4 border-t border-gray-200">
          <p class="text-sm text-gray-700 font-medium">{@current_user.display_name}</p>
          <p class="text-xs text-gray-400">@{@current_user.username}</p>
        </div>
      </div>

      <%!-- Main chat area --%>
      <div class="flex-1 flex flex-col min-w-0">
        <button
          type="button"
          class="md:hidden border-b border-gray-200 px-4 py-2 text-left text-sm text-gray-600 hover:bg-gray-50"
          x-on:click="sidebarOpen = !sidebarOpen"
          x-bind:aria-expanded="sidebarOpen"
        >
          <span x-text="sidebarOpen ? 'Hide details' : 'Rooms and people'"></span>
        </button>

        <div :if={@has_more} class="border-b border-gray-200 px-4 py-2 text-center">
          <button
            id="load-more-messages"
            type="button"
            phx-click="load_more"
            class="btn btn-ghost btn-xs"
          >
            Load older messages
          </button>
        </div>

        <%!-- Messages --%>
        <div
          class="flex-1 overflow-y-auto p-4 space-y-3"
          id="messages"
          phx-update="stream"
          phx-hook="ScrollBottom"
        >
          <div :for={{dom_id, message} <- @streams.messages} id={dom_id} class="flex gap-3">
            <div class="flex-shrink-0 w-8 h-8 bg-gray-200 flex items-center justify-center text-xs font-bold text-gray-600">
              {String.first(message.user.display_name)}
            </div>
            <div class="flex-1 min-w-0">
              <div class="flex items-baseline gap-2">
                <span class="text-sm font-semibold text-gray-900">{message.user.display_name}</span>
                <span class="text-xs text-gray-400">{format_time(message.inserted_at)}</span>
              </div>
              <p class="text-sm text-gray-700 break-words">{message.body}</p>
            </div>
          </div>
        </div>

        <%!-- Typing indicator --%>
        <div :if={@typing_users != []} class="px-4 py-1 text-xs text-gray-400 italic">
          {Enum.join(@typing_users, ", ")} {if length(@typing_users) == 1, do: "is", else: "are"} typing...
        </div>

        <%!-- Input --%>
        <div class="border-t border-gray-200 p-4">
          <form
            phx-submit="send_message"
            phx-change="typing"
            id="send-message-form"
            class="flex gap-2"
          >
            <input
              type="text"
              name="body"
              placeholder="Type a message..."
              autocomplete="off"
              class="input input-bordered flex-1 rounded-none"
              autofocus
            />
            <button type="submit" class="btn btn-neutral rounded-none">Send</button>
          </form>
        </div>
      </div>
    </div>
    """
  end

  defp format_time(datetime) do
    Calendar.strftime(datetime, "%H:%M")
  end
end
