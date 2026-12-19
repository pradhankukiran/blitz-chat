defmodule BlitzChatWeb.LobbyLiveTest do
  use BlitzChatWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias BlitzChat.Accounts

  defp user_fixture do
    {:ok, user} =
      Accounts.create_user(%{
        username: "u#{System.unique_integer([:positive])}",
        display_name: "Lobby User",
        password: "password123"
      })

    user
  end

  test "create room modal opens and closes without inline handlers", %{conn: conn} do
    user = user_fixture()
    conn = Plug.Test.init_test_session(conn, current_user_id: user.id)
    {:ok, view, html} = live(conn, "/")

    assert has_element?(view, "#empty-lobby")
    refute html =~ "onclick="
    refute has_element?(view, "#create_room_modal")

    view |> element("#new-room-button") |> render_click()
    assert has_element?(view, "#create_room_modal")

    render_hook(view, "close_modal", %{})
    refute has_element?(view, "#create_room_modal")
  end
end
