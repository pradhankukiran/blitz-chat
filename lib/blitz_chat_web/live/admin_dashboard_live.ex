defmodule BlitzChatWeb.AdminDashboardLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.Chat.RoomSupervisor

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      :timer.send_interval(5_000, :refresh)
    end

    {:ok,
     socket
     |> assign(:page_title, "Admin Dashboard")
     |> assign_stats()}
  end

  @impl true
  def handle_info(:refresh, socket) do
    {:noreply, assign_stats(socket)}
  end

  defp assign_stats(socket) do
    room_stats = RoomSupervisor.active_rooms()

    socket
    |> assign(:active_rooms, RoomSupervisor.active_room_count())
    |> assign(:room_stats, room_stats)
    |> assign(:total_messages, BlitzChat.Chat.message_count())
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <.h1 no_margin class="tracking-tight">Admin Dashboard</.h1>
          <div class="flex items-center gap-2">
            <.button
              link_type="live_redirect"
              to={~p"/"}
              variant="ghost"
              color="gray"
              size="sm"
            >
              &larr; Lobby
            </.button>
            <form action={~p"/logout"} method="post">
              <input type="hidden" name="_method" value="delete" />
              <input
                type="hidden"
                name="_csrf_token"
                value={Plug.CSRFProtection.get_csrf_token()}
              />
              <.button type="submit" variant="ghost" color="gray" size="sm">
                Exit admin
              </.button>
            </form>
          </div>
        </div>

        <div class="grid gap-4 sm:grid-cols-3">
          <.card>
            <div class="p-5">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
                Active Rooms
              </p>
              <p class="mt-1 text-3xl font-bold text-gray-900">{@active_rooms}</p>
            </div>
          </.card>
          <.card>
            <div class="p-5">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
                Total Messages
              </p>
              <p class="mt-1 text-3xl font-bold text-gray-900">{@total_messages}</p>
            </div>
          </.card>
          <.card>
            <div class="p-5">
              <p class="text-xs font-semibold uppercase tracking-wide text-gray-400">
                BEAM Processes
              </p>
              <p class="mt-1 text-3xl font-bold text-gray-900">
                {:erlang.system_info(:process_count)}
              </p>
            </div>
          </.card>
        </div>

        <.card>
          <div class="border-b border-gray-200 p-5">
            <.h2 no_margin>Active Room Processes</.h2>
          </div>
          <div class="p-5">
            <.table id="admin-room-processes" rows={@room_stats}>
              <:col :let={room} label="Room">
                <span class="font-medium text-gray-900">{room.room_slug}</span>
              </:col>
              <:col :let={room} label="Memory">
                <span class="text-gray-600">{format_bytes(room.memory)}</span>
              </:col>
              <:empty_state>
                No active room processes
              </:empty_state>
            </.table>
          </div>
        </.card>

        <.card>
          <div class="p-5">
            <.h2 no_margin class="mb-4">BEAM Runtime</.h2>
            <div class="grid gap-4 text-sm sm:grid-cols-2">
              <div class="flex justify-between gap-3">
                <span class="text-gray-400">Schedulers:</span>
                <span class="text-gray-900">{:erlang.system_info(:schedulers_online)}</span>
              </div>
              <div class="flex justify-between gap-3">
                <span class="text-gray-400">Atoms:</span>
                <span class="text-gray-900">{:erlang.system_info(:atom_count)}</span>
              </div>
              <div class="flex justify-between gap-3">
                <span class="text-gray-400">Total Memory:</span>
                <span class="text-gray-900">{format_bytes(:erlang.memory(:total))}</span>
              </div>
              <div class="flex justify-between gap-3">
                <span class="text-gray-400">Process Memory:</span>
                <span class="text-gray-900">{format_bytes(:erlang.memory(:processes))}</span>
              </div>
            </div>
          </div>
        </.card>
      </div>
    </Layouts.app>
    """
  end

  defp format_bytes(bytes) when bytes < 1024, do: "#{bytes} B"
  defp format_bytes(bytes) when bytes < 1_048_576, do: "#{Float.round(bytes / 1024, 1)} KB"
  defp format_bytes(bytes), do: "#{Float.round(bytes / 1_048_576, 1)} MB"
end
