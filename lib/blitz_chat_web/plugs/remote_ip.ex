defmodule BlitzChatWeb.Plugs.RemoteIp do
  @moduledoc """
  Resolves the client IP from trusted reverse-proxy headers when enabled.

  Only enable `:trust_proxy_headers` when the application is behind a proxy
  (such as Caddy in production) that overwrites the forwarding headers.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    if Application.get_env(:blitz_chat, :trust_proxy_headers, false) do
      case forwarded_ip(conn) do
        {:ok, ip} -> %{conn | remote_ip: ip}
        :error -> conn
      end
    else
      conn
    end
  end

  defp forwarded_ip(conn) do
    case get_req_header(conn, "x-real-ip") do
      [value | _] ->
        parse_ip(value)

      _ ->
        case get_req_header(conn, "x-forwarded-for") do
          [value | _] ->
            value
            |> String.split(",")
            |> List.last()
            |> parse_ip()

          _ ->
            :error
        end
    end
  end

  defp parse_ip(value) when is_binary(value) do
    case :inet.parse_address(String.to_charlist(String.trim(value))) do
      {:ok, ip} -> {:ok, ip}
      {:error, _} -> :error
    end
  end
end
