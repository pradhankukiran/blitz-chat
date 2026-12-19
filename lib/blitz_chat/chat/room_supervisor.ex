defmodule BlitzChat.Chat.RoomSupervisor do
  alias BlitzChat.Chat.RoomServer

  def start_room(room_id) do
    DynamicSupervisor.start_child(__MODULE__, {RoomServer, room_id})
  end

  def ensure_room_started(room_id) do
    do_ensure_room_started(room_id, 5)
  end

  defp do_ensure_room_started(room_id, attempts) do
    case Registry.lookup(BlitzChat.RoomRegistry, room_id) do
      [{pid, _}] when is_pid(pid) ->
        if Process.alive?(pid), do: {:ok, pid}, else: wait_and_retry(room_id, attempts)

      [] ->
        case start_room(room_id) do
          {:ok, pid} ->
            {:ok, pid}

          {:error, {:already_started, pid}} ->
            if Process.alive?(pid), do: {:ok, pid}, else: wait_and_retry(room_id, attempts)

          other ->
            other
        end
    end
  end

  defp wait_and_retry(room_id, attempts) when attempts > 1 do
    Process.sleep(10)
    do_ensure_room_started(room_id, attempts - 1)
  end

  defp wait_and_retry(_room_id, _attempts), do: {:error, :unavailable}

  def stop_room(room_id) do
    case Registry.lookup(BlitzChat.RoomRegistry, room_id) do
      [{pid, _}] when is_pid(pid) ->
        _ = DynamicSupervisor.terminate_child(__MODULE__, pid)
        :ok

      _ ->
        :ok
    end
  end

  def active_room_count do
    DynamicSupervisor.count_children(__MODULE__).active
  end

  def active_rooms do
    DynamicSupervisor.which_children(__MODULE__)
    |> Enum.flat_map(fn
      {_, pid, _, _} when is_pid(pid) -> [pid]
      _ -> []
    end)
    |> Task.async_stream(
      fn pid ->
        try do
          GenServer.call(pid, :get_stats, 1000)
        catch
          :exit, _ -> nil
        end
      end,
      max_concurrency: 10,
      timeout: 1100,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.flat_map(fn
      {:ok, stats} when not is_nil(stats) -> [stats]
      _ -> []
    end)
  end
end
