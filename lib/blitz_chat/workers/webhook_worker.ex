defmodule BlitzChat.Workers.WebhookWorker do
  use Oban.Worker, queue: :notifications, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"event" => event} = args}) do
    case System.get_env("NOTIFY_WEBHOOK_URL") do
      url when is_binary(url) and url != "" ->
        case Req.post(url, json: %{"event" => event, "payload" => args["payload"] || %{}}) do
          {:ok, %{status: status}} when status in 200..299 -> :ok
          {:ok, %{status: status}} -> {:error, {:http_status, status}}
          {:error, reason} -> {:error, reason}
        end

      _ ->
        :ok
    end
  end

  def perform(_job), do: :ok
end
