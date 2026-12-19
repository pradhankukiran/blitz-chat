defmodule BlitzChatWeb.PageControllerTest do
  use BlitzChatWeb.ConnCase, async: true

  test "GET / opens the lobby directly as a guest", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ "BlitzChat"
    assert get_session(conn, :current_user_id)
  end
end
