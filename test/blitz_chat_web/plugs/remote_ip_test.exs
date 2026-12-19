defmodule BlitzChatWeb.Plugs.RemoteIpTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias BlitzChatWeb.Plugs.RemoteIp

  setup do
    previous = Application.get_env(:blitz_chat, :trust_proxy_headers, false)
    on_exit(fn -> Application.put_env(:blitz_chat, :trust_proxy_headers, previous) end)
    :ok
  end

  test "ignores forwarding headers when proxy trust is disabled" do
    Application.put_env(:blitz_chat, :trust_proxy_headers, false)

    conn =
      conn(:get, "/")
      |> put_req_header("x-real-ip", "203.0.113.10")
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> RemoteIp.call([])

    assert conn.remote_ip == {127, 0, 0, 1}
  end

  test "uses x-real-ip when proxy trust is enabled" do
    Application.put_env(:blitz_chat, :trust_proxy_headers, true)

    conn =
      conn(:get, "/")
      |> put_req_header("x-real-ip", "203.0.113.10")
      |> RemoteIp.call([])

    assert conn.remote_ip == {203, 0, 113, 10}
  end

  test "falls back to the last x-forwarded-for entry" do
    Application.put_env(:blitz_chat, :trust_proxy_headers, true)

    conn =
      conn(:get, "/")
      |> put_req_header("x-forwarded-for", "198.51.100.7, 203.0.113.10")
      |> RemoteIp.call([])

    assert conn.remote_ip == {203, 0, 113, 10}
  end

  test "ignores malformed forwarding headers" do
    Application.put_env(:blitz_chat, :trust_proxy_headers, true)

    conn =
      conn(:get, "/")
      |> put_req_header("x-real-ip", "not-an-ip")
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> RemoteIp.call([])

    assert conn.remote_ip == {127, 0, 0, 1}
  end
end
