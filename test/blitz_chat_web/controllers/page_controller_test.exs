defmodule BlitzChatWeb.PageControllerTest do
  use BlitzChatWeb.ConnCase, async: true

  test "GET / opens the lobby directly as a guest", %{conn: conn} do
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)
    assert body =~ "Welcome, Guest"
    assert get_session(conn, :current_user_id)
  end
end
