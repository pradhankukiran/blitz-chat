defmodule BlitzChatWeb.Plugs.MetricsAuth do
  @moduledoc """
  Protects `/metrics` with a shared secret.

  When `:metrics_token` is configured (production), requests must present it via
  `Authorization: Bearer <token>` or `x-metrics-token: <token>`.

  When the token is not configured (dev/test default), access is allowed so local
  scraping still works. Production runtime config should always set the token.
  """
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    case Application.get_env(:blitz_chat, :metrics_token) do
      token when is_binary(token) and token != "" ->
        if authorized?(conn, token), do: conn, else: deny(conn)

      _ ->
        conn
    end
  end

  defp authorized?(conn, expected) do
    bearer_ok? =
      case get_req_header(conn, "authorization") do
        ["Bearer " <> token] -> Plug.Crypto.secure_compare(token, expected)
        _ -> false
      end

    header_ok? =
      case get_req_header(conn, "x-metrics-token") do
        [token] -> Plug.Crypto.secure_compare(token, expected)
        _ -> false
      end

    bearer_ok? or header_ok?
  end

  defp deny(conn) do
    conn
    |> put_status(:unauthorized)
    |> Phoenix.Controller.json(%{
      error: %{code: "unauthorized", message: "Invalid or missing metrics token"}
    })
    |> halt()
  end
end
