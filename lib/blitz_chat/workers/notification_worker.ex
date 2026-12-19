defmodule BlitzChat.Workers.NotificationWorker do
  use Oban.Worker, queue: :notifications, max_attempts: 3

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    with :ok <- maybe_send_email(args) do
      maybe_send_webhook(args)
    end
  end

  defp maybe_send_email(args) do
    case System.get_env("NOTIFY_EMAIL") do
      email when is_binary(email) and email != "" ->
        import Swoosh.Email

        event = args["event"] || "notification"

        message =
          new()
          |> from({"BlitzChat", System.get_env("MAIL_FROM", "noreply@blitzchat.local")})
          |> to(email)
          |> subject("BlitzChat: #{event}")
          |> text_body("""
          Event: #{event}
          Room: #{args["room_name"] || "-"}
          Slug: #{args["room_slug"] || "-"}
          Time: #{args["inserted_at"] || DateTime.utc_now() |> DateTime.to_iso8601()}
          """)

        case BlitzChat.Mailer.deliver(message) do
          {:ok, _result} -> :ok
          {:error, reason} -> {:error, reason}
        end

      _ ->
        :ok
    end
  end

  defp maybe_send_webhook(args) do
    case System.get_env("NOTIFY_WEBHOOK_URL") do
      url when is_binary(url) and url != "" ->
        case Req.post(url, json: args, receive_timeout: 5_000) do
          {:ok, %{status: status}} when status in 200..299 -> :ok
          {:ok, %{status: status}} -> {:error, {:http_status, status}}
          {:error, reason} -> {:error, reason}
        end

      _ ->
        :ok
    end
  end
end
