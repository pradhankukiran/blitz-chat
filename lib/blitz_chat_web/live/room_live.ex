defmodule BlitzChatWeb.RoomLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.Chat
  alias BlitzChat.Chat.{Message, Room, RoomSupervisor}
  alias BlitzChatWeb.Presence
  alias PetalComponents.Chat, as: ChatUI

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
    topic = room_topic(room.id)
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
     |> assign(:editing_message_id, nil)
     |> assign(:search_query, "")
     |> allow_upload(:attachments,
       accept: ~w(.jpg .jpeg .png .gif .webp .pdf .txt),
       max_entries: 3,
       max_file_size: 5_000_000,
       auto_upload: true
     )
     |> stream(:messages, messages), temporary_assigns: []}
  end

  @impl true
  def handle_event("send_message", %{"body" => body}, socket) when is_binary(body) do
    body = String.trim(body)

    attachments =
      consume_uploaded_entries(socket, :attachments, fn %{path: path}, entry ->
        binary = File.read!(path)
        binary = BlitzChat.Uploads.optimize_image(binary, entry.client_type)

        case BlitzChat.Storage.store(binary, entry.client_name, entry.client_type) do
          {:ok, url} ->
            {:ok,
             %{
               filename: entry.client_name,
               content_type: entry.client_type,
               size: byte_size(binary),
               url: url
             }}

          {:error, _reason} ->
            {:ok, nil}
        end
      end)
      |> Enum.reject(&is_nil/1)

    body = if body == "" and attachments != [], do: "(attachment)", else: body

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
               body,
               attachments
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
  def handle_event("cancel_upload", %{"ref" => ref}, socket) do
    {:noreply, cancel_upload(socket, :attachments, ref)}
  end

  @impl true
  def handle_event("search_messages", %{"q" => query}, socket) when is_binary(query) do
    query = String.trim(query)
    room_id = socket.assigns.room.id

    if query == "" do
      messages = Chat.list_messages(room_id, limit: 50)

      oldest =
        case messages do
          [%{inserted_at: at} | _] -> at
          _ -> nil
        end

      {:noreply,
       socket
       |> assign(:search_query, "")
       |> assign(:oldest_message_at, oldest)
       |> assign(:has_more, length(messages) == 50)
       |> stream(:messages, messages, reset: true)}
    else
      results = Chat.search_messages(room_id, query, limit: 100)

      {:noreply,
       socket
       |> assign(:search_query, query)
       |> assign(:has_more, false)
       |> stream(:messages, results, reset: true)}
    end
  end

  def handle_event("search_messages", _params, socket), do: {:noreply, socket}

  def handle_event("clear_search", _params, socket) do
    handle_event("search_messages", %{"q" => ""}, socket)
  end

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
  def handle_event("edit_message", %{"id" => id}, socket) when is_binary(id) do
    with %Message{} = message <- Chat.get_message(id),
         true <- message.room_id == socket.assigns.room.id,
         true <- can_manage_message?(socket.assigns.current_user, socket.assigns.room, message) do
      {:noreply,
       socket
       |> assign(:editing_message_id, message.id)
       |> stream_insert(:messages, message)}
    else
      _ -> {:noreply, put_flash(socket, :error, "You can only edit your own messages")}
    end
  end

  def handle_event("edit_message", _params, socket), do: {:noreply, socket}

  def handle_event("cancel_edit", _params, socket) do
    {:noreply, assign(socket, :editing_message_id, nil)}
  end

  @impl true
  def handle_event("save_edit", %{"message_id" => id, "body" => body}, socket)
      when is_binary(id) and is_binary(body) do
    body = String.trim(body)
    user = socket.assigns.current_user
    room = socket.assigns.room

    cond do
      body == "" ->
        {:noreply, put_flash(socket, :error, "Message cannot be empty")}

      true ->
        with %Message{} = message <- Chat.get_message(id),
             true <- message.room_id == room.id,
             true <- can_manage_message?(user, room, message),
             {:ok, updated} <-
               Chat.update_message(id, user.id, %{body: body}, admin: room_admin?(user, room)) do
          Phoenix.PubSub.broadcast(
            BlitzChat.PubSub,
            room_topic(room.id),
            {:message_updated, updated}
          )

          {:noreply, assign(socket, :editing_message_id, nil)}
        else
          {:error, %Ecto.Changeset{}} ->
            {:noreply, put_flash(socket, :error, "Message is too long")}

          _ ->
            {:noreply, put_flash(socket, :error, "Could not update message")}
        end
    end
  end

  def handle_event("save_edit", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("delete_message", %{"id" => id}, socket) when is_binary(id) do
    user = socket.assigns.current_user
    room = socket.assigns.room

    with %Message{} = message <- Chat.get_message(id),
         true <- message.room_id == room.id,
         true <- can_manage_message?(user, room, message),
         {:ok, deleted} <- Chat.delete_message(id, user.id, admin: room_admin?(user, room)) do
      Phoenix.PubSub.broadcast(
        BlitzChat.PubSub,
        room_topic(room.id),
        {:message_deleted, deleted.id}
      )

      {:noreply, socket}
    else
      _ -> {:noreply, put_flash(socket, :error, "Could not delete message")}
    end
  end

  def handle_event("delete_message", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("archive_room", _params, socket) do
    room = socket.assigns.room

    if can_manage_room?(socket.assigns.current_user, room) do
      case Chat.archive_room(room) do
        {:ok, _room} ->
          RoomSupervisor.stop_room(room.id)
          Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_removed, room.id})

          {:noreply,
           socket
           |> put_flash(:info, "Room archived")
           |> push_navigate(to: ~p"/")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Could not archive room")}
      end
    else
      {:noreply, put_flash(socket, :error, "Not allowed")}
    end
  end

  @impl true
  def handle_event("delete_room", _params, socket) do
    room = socket.assigns.room

    if can_manage_room?(socket.assigns.current_user, room) do
      case Chat.delete_room(room) do
        {:ok, _room} ->
          RoomSupervisor.stop_room(room.id)
          Phoenix.PubSub.broadcast(BlitzChat.PubSub, "lobby", {:room_removed, room.id})

          {:noreply,
           socket
           |> put_flash(:info, "Room deleted")
           |> push_navigate(to: ~p"/")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Could not delete room")}
      end
    else
      {:noreply, put_flash(socket, :error, "Not allowed")}
    end
  end

  @impl true
  def handle_info({:new_message, %Message{} = message}, socket) do
    if socket.assigns.search_query == "" do
      {:noreply, stream_insert(socket, :messages, message, limit: -200)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:message_updated, %Message{} = message}, socket) do
    {:noreply, stream_insert(socket, :messages, message)}
  end

  def handle_info({:message_deleted, message_id}, socket) do
    editing_id =
      if socket.assigns.editing_message_id == message_id,
        do: nil,
        else: socket.assigns.editing_message_id

    {:noreply,
     socket
     |> assign(:editing_message_id, editing_id)
     |> stream_delete(:messages, %Message{id: message_id})}
  end

  def handle_info(:clear_typing, socket) do
    {:noreply, stop_typing(socket)}
  end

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

  defp room_topic(room_id), do: "room:#{room_id}"
  defp presence_topic(room_id), do: "room_presence:#{room_id}"

  defp presence_list(presences) do
    presences
    |> Enum.flat_map(fn {_user_id, %{metas: [meta | _]}} -> [meta] end)
    |> Enum.sort_by(& &1.display_name)
  end

  def can_manage_room?(user, room) do
    user.admin or room.created_by == user.id
  end

  def can_manage_message?(user, room, message) do
    user.id == message.user_id or can_manage_room?(user, room)
  end

  defp room_admin?(user, room), do: can_manage_room?(user, room)

  defp format_time(datetime), do: Calendar.strftime(datetime, "%H:%M")

  @impl true
  def render(assigns) do
    ~H"""
    <div class="flex h-screen bg-gray-50" x-data="{ sidebarOpen: false }">
      <Layouts.flash_group flash={@flash} />

      <%!-- Sidebar --%>
      <div
        class="w-72 border-r border-gray-200 bg-white flex-col"
        x-bind:class="sidebarOpen ? 'flex fixed inset-y-0 left-0 z-40 shadow-xl md:static md:shadow-none' : 'hidden md:flex'"
      >
        <div class="border-b border-gray-200 p-4">
          <div class="flex items-center justify-between gap-2">
            <.a to={~p"/"} link_type="live_redirect" class="text-sm text-gray-500 hover:text-gray-700">
              &larr; Back to Lobby
            </.a>
            <button
              type="button"
              class="text-gray-400 hover:text-gray-600 md:hidden"
              x-on:click="sidebarOpen = false"
              aria-label="Close sidebar"
            >
              &times;
            </button>
          </div>
          <div class="mt-3 flex items-start justify-between gap-2">
            <.h2 no_margin>{@room.name}</.h2>
            <button
              type="button"
              class="shrink-0 rounded-md border border-gray-200 px-2 py-1 text-[11px] text-gray-500 hover:bg-gray-50"
              x-data="copyLink"
              data-copy={BlitzChatWeb.Endpoint.url() <> "/rooms/#{@room.slug}"}
              x-on:click="copy"
            >
              <span x-text="copied ? 'Copied!' : 'Copy link'">Copy link</span>
            </button>
          </div>
          <.p class="mt-1 text-xs text-gray-500">
            {@room.description || "No description yet"}
          </.p>
        </div>

        <div class="flex-1 overflow-y-auto p-4">
          <h3 class="mb-3 text-xs font-semibold uppercase tracking-wide text-gray-400">
            Online ({map_size(@presences)})
          </h3>
          <.p :if={map_size(@presences) == 0} class="text-xs text-gray-400">
            No one else is here yet.
          </.p>
          <ul class="space-y-3">
            <li :for={user <- presence_list(@presences)} class="flex items-center gap-2 text-sm">
              <.avatar name={user.display_name} size="xs" random_color />
              <span class="truncate text-gray-700">{user.display_name}</span>
              <span :if={user.typing} class="ml-auto text-xs italic text-gray-400">
                typing...
              </span>
            </li>
          </ul>
        </div>

        <div class="border-t border-gray-200 p-4">
          <div class="flex items-center gap-2">
            <.avatar name={@current_user.display_name} size="sm" random_color />
            <div class="min-w-0">
              <p class="truncate text-sm font-medium text-gray-700">
                {@current_user.display_name}
              </p>
              <p class="truncate text-xs text-gray-400">@{@current_user.username}</p>
            </div>
          </div>
        </div>

        <div
          :if={can_manage_room?(@current_user, @room)}
          class="space-y-2 border-t border-gray-200 p-4"
        >
          <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
            Manage room
          </p>
          <div class="flex gap-2">
            <.button
              type="button"
              size="xs"
              variant="ghost"
              color="gray"
              phx-click="archive_room"
              data-confirm="Archive this room?"
            >
              Archive
            </.button>
            <.button
              type="button"
              size="xs"
              variant="ghost"
              color="danger"
              phx-click="delete_room"
              data-confirm="Delete this room permanently?"
            >
              Delete
            </.button>
          </div>
        </div>
      </div>

      <%!-- Main chat area --%>
      <div class="flex min-w-0 flex-1 flex-col">
        <button
          type="button"
          class="border-b border-gray-200 bg-white px-4 py-2 text-left text-sm text-gray-600 hover:bg-gray-50 md:hidden"
          x-on:click="sidebarOpen = !sidebarOpen"
          x-bind:aria-expanded="sidebarOpen"
        >
          <span x-text="sidebarOpen ? 'Hide details' : 'Rooms and people'"></span>
        </button>

        <form
          phx-submit="search_messages"
          id="search-messages-form"
          class="flex flex-wrap items-center gap-2 border-b border-gray-200 bg-white px-4 py-2"
        >
          <.input
            type="search"
            name="q"
            id="message-search"
            value={@search_query}
            placeholder="Search messages..."
            class="min-w-40 flex-1"
          />
          <.button type="submit" variant="ghost" color="gray" size="xs">
            Search
          </.button>
          <.button
            :if={@search_query != ""}
            type="button"
            variant="ghost"
            color="gray"
            size="xs"
            phx-click="clear_search"
          >
            Clear
          </.button>
          <.badge :if={@search_query != ""} color="info" variant="soft" size="xs">
            Results for “{@search_query}”
          </.badge>
        </form>

        <div
          :if={@has_more and @search_query == ""}
          class="border-b border-gray-200 bg-white px-4 py-2 text-center"
        >
          <.button
            id="load-more-messages"
            type="button"
            phx-click="load_more"
            variant="ghost"
            color="gray"
            size="xs"
          >
            Load older messages
          </.button>
        </div>

        <%!-- Messages --%>
        <div class="relative min-h-0 flex-1">
          <div
            class="h-full space-y-4 overflow-y-auto p-4"
            id="messages"
            phx-update="stream"
            phx-hook="ScrollBottom"
          >
            <.empty
              id="empty-chat"
              variant="compact"
              size="sm"
              title={if @search_query == "", do: "No messages yet", else: "No matching messages"}
              description={
                if @search_query == "",
                  do: "Say hello to start the conversation.",
                  else: "Try a different search phrase."
              }
              class="hidden only:block"
            />

            <div :for={{dom_id, message} <- @streams.messages} id={dom_id}>
              <ChatUI.chat_message role={
                if message.user_id == @current_user.id, do: "user", else: "assistant"
              }>
                <:avatar>
                  <.avatar name={message.user.display_name} size="sm" random_color />
                </:avatar>

                <div class="flex flex-wrap items-baseline gap-2">
                  <span class="text-sm font-semibold text-gray-900">
                    {message.user.display_name}
                  </span>
                  <span class="text-xs text-gray-400">{format_time(message.inserted_at)}</span>
                  <span :if={message.edited_at} class="text-[11px] italic text-gray-400">
                    edited
                  </span>
                </div>

                <%= if @editing_message_id == message.id do %>
                  <form
                    phx-submit="save_edit"
                    id={"edit-form-#{message.id}"}
                    class="mt-2 space-y-2"
                  >
                    <input type="hidden" name="message_id" value={message.id} />
                    <.input
                      type="textarea"
                      name="body"
                      id={"edit-body-#{message.id}"}
                      value={message.body}
                      rows="2"
                      maxlength="5000"
                      required
                      class="w-full"
                    />
                    <div class="flex gap-2">
                      <.button type="submit" size="xs">
                        Save
                      </.button>
                      <.button
                        type="button"
                        variant="ghost"
                        color="gray"
                        size="xs"
                        phx-click="cancel_edit"
                      >
                        Cancel
                      </.button>
                    </div>
                  </form>
                <% else %>
                  <div class="mt-1 break-words text-sm text-gray-700">
                    <ChatUI.markdown content={message.body} />
                  </div>

                  <div
                    :if={message.attachments != []}
                    class="mt-2 flex flex-wrap gap-2"
                  >
                    <div :for={attachment <- message.attachments} class="max-w-full">
                      <%= if String.starts_with?(attachment.content_type || "", "image/") do %>
                        <.a
                          to={attachment.url}
                          link_type="a"
                          target="_blank"
                          rel="noopener"
                          class="block"
                        >
                          <img
                            src={attachment.url}
                            alt={attachment.filename}
                            class="max-h-48 max-w-full rounded-lg border border-gray-200"
                          />
                        </.a>
                      <% else %>
                        <.a
                          to={attachment.url}
                          link_type="a"
                          target="_blank"
                          rel="noopener"
                          class="flex items-center gap-1.5 rounded-lg border border-gray-200 bg-gray-50 px-2.5 py-1.5 text-xs text-gray-700 hover:bg-gray-100"
                        >
                          <.icon name="hero-paper-clip" class="size-3.5" />
                          <span class="max-w-[14rem] truncate">{attachment.filename}</span>
                        </.a>
                      <% end %>
                    </div>
                  </div>

                  <div
                    :if={can_manage_message?(@current_user, @room, message)}
                    class="mt-1 flex gap-1"
                  >
                    <.button
                      type="button"
                      variant="ghost"
                      color="gray"
                      size="xs"
                      class="px-1.5 py-0.5 text-[11px]"
                      phx-click="edit_message"
                      phx-value-id={message.id}
                    >
                      Edit
                    </.button>
                    <.button
                      type="button"
                      variant="ghost"
                      color="danger"
                      size="xs"
                      class="px-1.5 py-0.5 text-[11px]"
                      phx-click="delete_message"
                      phx-value-id={message.id}
                      data-confirm="Delete this message?"
                    >
                      Delete
                    </.button>
                  </div>
                <% end %>
              </ChatUI.chat_message>
            </div>
          </div>

          <button
            id="new-messages-indicator"
            type="button"
            class="absolute bottom-4 left-1/2 hidden -translate-x-1/2 rounded-full bg-gray-900 px-3 py-1.5 text-xs font-medium text-white shadow-lg hover:bg-gray-800"
          >
            New messages ↓
          </button>
        </div>

        <%!-- Typing indicator --%>
        <div
          :if={@typing_users != []}
          class="border-t border-gray-100 bg-white px-4 py-1.5 text-xs italic text-gray-400"
        >
          {Enum.join(@typing_users, ", ")} {if length(@typing_users) == 1, do: "is", else: "are"} typing...
        </div>

        <%!-- Input --%>
        <div class="border-t border-gray-200 bg-white p-4">
          <form
            phx-submit="send_message"
            phx-change="typing"
            id="send-message-form"
            class="space-y-2"
            phx-drop-target={@uploads.attachments.ref}
          >
            <div class="flex gap-2">
              <.input
                type="text"
                name="body"
                id="message-body"
                placeholder="Type a message..."
                autocomplete="off"
                maxlength="5000"
                autofocus
                class="flex-1"
              />
              <.button type="submit">
                Send
              </.button>
            </div>

            <div class="flex flex-wrap items-center gap-2">
              <.live_file_input upload={@uploads.attachments} class="text-xs text-gray-500" />
              <span class="text-xs text-gray-400">
                Images, PDF, or text · up to 5 MB
              </span>
            </div>

            <div
              :if={@uploads.attachments.entries != []}
              class="flex flex-wrap gap-2"
            >
              <div
                :for={entry <- @uploads.attachments.entries}
                class="flex items-center gap-2 rounded-lg border border-gray-200 bg-gray-50 px-2 py-1 text-xs text-gray-600"
              >
                <span class="max-w-[12rem] truncate">{entry.client_name}</span>
                <span class="text-[10px] text-gray-400">{entry.progress}%</span>
                <button
                  type="button"
                  class="text-gray-400 hover:text-danger-600"
                  phx-click="cancel_upload"
                  phx-value-ref={entry.ref}
                  aria-label="Remove upload"
                >
                  &times;
                </button>
                <p
                  :for={error <- upload_errors(@uploads.attachments, entry)}
                  class="text-xs text-danger-600"
                >
                  {upload_error_message(error)}
                </p>
              </div>
            </div>

            <p
              :for={error <- upload_errors(@uploads.attachments)}
              class="text-xs text-danger-600"
            >
              {upload_error_message(error)}
            </p>
          </form>
        </div>
      </div>
    </div>
    """
  end

  defp upload_error_message(:too_large), do: "File is too large (max 5 MB)"
  defp upload_error_message(:too_many_files), do: "Too many files selected (max 3)"
  defp upload_error_message(:not_accepted), do: "File type is not allowed"
  defp upload_error_message(:external_already_uploaded), do: "File was already uploaded"
  defp upload_error_message(_), do: "Upload failed"
end
