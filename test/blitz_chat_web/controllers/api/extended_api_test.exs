defmodule BlitzChatWeb.Api.ExtendedApiTest do
  use BlitzChatWeb.ConnCase, async: false

  alias BlitzChat.{Accounts, ApiKeys, Chat}

  setup %{conn: conn} do
    {:ok, user} =
      Accounts.create_user(%{
        username: "api#{System.unique_integer([:positive])}",
        display_name: "API",
        password: "password123"
      })

    {:ok, _key, raw} = ApiKeys.create_key(%{label: "test", scopes: ["read", "write"]}, user.id)
    {:ok, room} = Chat.create_room(%{name: "Room #{System.unique_integer([:positive])}"}, user.id)
    {:ok, message} = Chat.create_message(%{body: "hello search world"}, room.id, user.id)

    conn = put_req_header(conn, "authorization", "Bearer " <> raw)
    %{conn: conn, user: user, room: room, message: message}
  end

  test "searches, edits, and deletes messages over the API", %{
    conn: conn,
    room: room,
    message: message
  } do
    conn = get(conn, "/api/v1/rooms/#{room.id}/messages/search?q=search")
    assert [%{"id" => id}] = json_response(conn, 200)["data"]
    assert id == message.id

    conn = put(conn, "/api/v1/rooms/#{room.id}/messages/#{message.id}", %{body: "updated body"})
    assert json_response(conn, 200)["data"]["body"] == "updated body"
    assert Chat.get_message(message.id).body == "updated body"

    conn = delete(conn, "/api/v1/rooms/#{room.id}/messages/#{message.id}")
    assert response(conn, 204)
    assert Chat.get_message(message.id) == nil
  end

  test "updates, archives, and deletes a room over the API", %{conn: conn, room: room} do
    conn = patch(conn, "/api/v1/rooms/#{room.id}", %{description: "new description"})
    assert json_response(conn, 200)["data"]["description"] == "new description"

    conn = post(conn, "/api/v1/rooms/#{room.id}/archive")
    assert json_response(conn, 200)["data"]["is_archived"] == true

    conn =
      delete(
        build_conn()
        |> put_req_header("authorization", get_req_header(conn, "authorization") |> hd()),
        "/api/v1/rooms/#{room.id}"
      )

    assert response(conn, 204)
    assert Chat.get_room(room.id) == nil
  end
end
