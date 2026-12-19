defmodule BlitzChatWeb.Plugs.SecurityHeaders do
  @moduledoc false
  import Plug.Conn

  @permissions_policy "camera=(), microphone=(), geolocation=(), payment=(), usb=()"
  @referrer_policy "strict-origin-when-cross-origin"

  def init(opts), do: opts

  def call(conn, _opts) do
    nonce = :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)

    conn
    |> assign(:script_src_nonce, nonce)
    |> assign(:style_src_nonce, nonce)
    |> put_resp_header("content-security-policy", build_csp(conn, nonce))
    |> put_resp_header("permissions-policy", @permissions_policy)
    |> put_resp_header("referrer-policy", @referrer_policy)
  end

  defp build_csp(conn, nonce) do
    swagger_origin =
      if String.starts_with?(conn.request_path, "/swaggerui") do
        " https://cdnjs.cloudflare.com"
      else
        ""
      end

    "default-src 'self'; " <>
      "script-src 'self' 'nonce-#{nonce}'#{swagger_origin}; " <>
      "style-src 'self' 'unsafe-inline'#{swagger_origin}; " <>
      "connect-src 'self' ws: wss:; " <>
      "img-src 'self' data: https:#{swagger_origin}; " <>
      "font-src 'self' data:#{swagger_origin}; " <>
      "frame-ancestors 'none'; " <>
      "base-uri 'self'; " <>
      "form-action 'self'"
  end
end
