defmodule BlitzChatWeb.Plugs.SecurityHeadersTest do
  use ExUnit.Case, async: true

  import Plug.Conn
  import Plug.Test

  alias BlitzChatWeb.Plugs.SecurityHeaders

  test "adds nonce-based CSP and nonce assigns" do
    conn = conn(:get, "/") |> SecurityHeaders.call([])

    nonce = conn.assigns.script_src_nonce
    assert is_binary(nonce) and nonce != ""
    assert conn.assigns.style_src_nonce == nonce

    [csp] = get_resp_header(conn, "content-security-policy")
    assert csp =~ "script-src 'self' 'nonce-#{nonce}'"
    refute csp =~ "cdnjs.cloudflare.com"
  end

  test "allows Swagger UI CDN assets on the Swagger UI route only" do
    conn(:get, "/swaggerui/")
    |> SecurityHeaders.call([])
    |> then(fn conn ->
      [csp] = get_resp_header(conn, "content-security-policy")

      assert csp =~
               "script-src 'self' 'nonce-#{conn.assigns.script_src_nonce}' https://cdnjs.cloudflare.com"

      assert csp =~ "style-src 'self' 'unsafe-inline' https://cdnjs.cloudflare.com"
    end)
  end
end
