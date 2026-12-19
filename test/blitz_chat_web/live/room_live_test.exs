defmodule BlitzChatWeb.RoomLiveTest do
  use BlitzChatWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias BlitzChat.{Accounts, Chat}

  defp user_fixture do
    {:ok, user} =
      Accounts.create_user(%{
        username: "u#{System.unique_integer([:positive])}",
        display_name: "Room User",
        password: "password123"
      })

    user
  end

  defp logged_in(conn, user) do
    Plug.Test.init_test_session(conn, current_user_id: user.id)
  end

  test "shows load-more button when more than 50 messages exist", %{conn: conn} do
    user = user_fixture()

    {:ok, room} =
      Chat.create_room(%{name: "History #{System.unique_integer([:positive])}"}, user.id)

    for i <- 1..55 do
      {:ok, _} = Chat.create_message(%{body: "message #{i}"}, room.id, user.id)
    end

    {:ok, view, html} = live(logged_in(conn, user), "/rooms/#{room.slug}")
    assert html =~ ~s(x-data="{ sidebarOpen: false }")
    assert has_element?(view, "#load-more-messages")

    view |> element("#load-more-messages") |> render_click()
    refute has_element?(view, "#load-more-messages")
  end

  test "malformed send_message event does not crash the LiveView", %{conn: conn} do
    user = user_fixture()

    {:ok, room} =
      Chat.create_room(%{name: "Robust #{System.unique_integer([:positive])}"}, user.id)

    {:ok, view, _html} = live(logged_in(conn, user), "/rooms/#{room.slug}")
    pid = view.pid

    render_hook(view, "send_message", %{"body" => 123})
    render_hook(view, "send_message", %{})

    assert Process.alive?(pid)
    assert has_element?(view, "#messages")
  end

  test "author can edit and delete a room message", %{conn: conn} do
    user = user_fixture()

    {:ok, room} =
      Chat.create_room(%{name: "Editable #{System.unique_integer([:positive])}"}, user.id)

    {:ok, message} = Chat.create_message(%{body: "original text"}, room.id, user.id)

    {:ok, view, _html} = live(logged_in(conn, user), "/rooms/#{room.slug}")

    view
    |> element("button[phx-click='edit_message'][phx-value-id='#{message.id}']")
    |> render_click()

    view |> form("#edit-form-#{message.id}", %{"body" => "edited text"}) |> render_submit()
    assert Chat.get_message(message.id).body == "edited text"

    view
    |> element("button[phx-click='delete_message'][phx-value-id='#{message.id}']")
    |> render_click()

    assert Chat.get_message(message.id) == nil
  end

  test "creator can archive a room", %{conn: conn} do
    user = user_fixture()

    {:ok, room} =
      Chat.create_room(%{name: "Archive #{System.unique_integer([:positive])}"}, user.id)

    {:ok, view, _html} = live(logged_in(conn, user), "/rooms/#{room.slug}")
    view |> element("button[phx-click='archive_room']") |> render_click()

    assert_redirect(view, "/")
    assert Chat.get_room!(room.id).is_archived
  end
end
