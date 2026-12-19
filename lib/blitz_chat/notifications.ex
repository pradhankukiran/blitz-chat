defmodule BlitzChat.Notifications do
  @moduledoc false

  @doc "Enqueues background notification work for a newly created room."
  def enqueue_room_created(room) do
    %{
      "event" => "room_created",
      "room_name" => room.name,
      "room_slug" => room.slug,
      "inserted_at" => DateTime.utc_now() |> DateTime.to_iso8601()
    }
    |> BlitzChat.Workers.NotificationWorker.new()
    |> Oban.insert()
  end

  @doc "Enqueues a webhook delivery through Oban and Req."
  def enqueue_webhook(event, payload) when is_binary(event) and is_map(payload) do
    %{"event" => event, "payload" => payload}
    |> BlitzChat.Workers.WebhookWorker.new()
    |> Oban.insert()
  end
end
