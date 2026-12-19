defmodule BlitzChatWeb.Plugs.RateLimit do
  @moduledoc false
  import Plug.Conn

  def init(opts) do
    %{
      bucket: Keyword.fetch!(opts, :bucket),
      limit: Keyword.fetch!(opts, :limit),
      window_ms: Keyword.fetch!(opts, :window_ms),
      key_fn: Keyword.get(opts, :key_fn, &__MODULE__.default_key/1)
    }
  end

  def call(conn, %{bucket: bucket, limit: limit, window_ms: window_ms, key_fn: key_fn}) do
    full_key = "#{bucket}:#{key_fn.(conn)}"

    case BlitzChat.RateLimiter.hit(full_key, window_ms, limit) do
      {:allow, _count} ->
        conn

      {:deny, retry_after_ms} ->
        retry_after_seconds = max(div(retry_after_ms + 999, 1000), 1)

        conn
        |> put_resp_header("retry-after", Integer.to_string(retry_after_seconds))
        |> put_status(:too_many_requests)
        |> Phoenix.Controller.json(%{
          error: %{code: "rate_limited", message: "Too many requests"}
        })
        |> halt()
    end
  end

  def check(bucket, key, limit, window_ms) do
    BlitzChat.RateLimiter.hit("#{bucket}:#{key}", window_ms, limit)
  end

  @doc false
  def default_key(conn) do
    case conn.assigns[:api_key] do
      %{id: id} -> "key:#{id}"
      _ -> "ip:#{format_ip(conn.remote_ip)}"
    end
  end

  defp format_ip({a, b, c, d}), do: "#{a}.#{b}.#{c}.#{d}"
  defp format_ip({a, b, c, d, e, f, g, h}), do: "#{a}:#{b}:#{c}:#{d}:#{e}:#{f}:#{g}:#{h}"
  defp format_ip(_), do: "unknown"
end
