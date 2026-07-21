defmodule BlitzChatWeb.Plugs.MetricsAuthTest do
  use BlitzChatWeb.ConnCase, async: true

  setup do
    previous = Application.get_env(:blitz_chat, :metrics_token)
    on_exit(fn -> Application.put_env(:blitz_chat, :metrics_token, previous) end)
    :ok
  end

  test "allows scrape when metrics token is not configured", %{conn: conn} do
    Application.put_env(:blitz_chat, :metrics_token, nil)
    conn = get(conn, "/metrics")
    assert response(conn, 200)
  end

  test "rejects scrape without token when configured", %{conn: conn} do
    Application.put_env(:blitz_chat, :metrics_token, "secret-metrics-token")
    conn = get(conn, "/metrics")
    assert json_response(conn, 401)["error"]["code"] == "unauthorized"
  end

  test "allows scrape with Bearer token", %{conn: conn} do
    Application.put_env(:blitz_chat, :metrics_token, "secret-metrics-token")

    conn =
      conn
      |> put_req_header("authorization", "Bearer secret-metrics-token")
      |> get("/metrics")

    assert response(conn, 200)
  end

  test "allows scrape with x-metrics-token header", %{conn: conn} do
    Application.put_env(:blitz_chat, :metrics_token, "secret-metrics-token")

    conn =
      conn
      |> put_req_header("x-metrics-token", "secret-metrics-token")
      |> get("/metrics")

    assert response(conn, 200)
  end
end
