defmodule BlitzChat.Chat.RoomJoinConcurrencyTest do
  use BlitzChat.DataCase, async: false

  alias BlitzChat.{Accounts, Chat}

  defp user_fixture do
    {:ok, user} =
      Accounts.create_user(%{
        username: "u#{System.unique_integer([:positive])}",
        display_name: "Test User",
        password: "password123"
      })

    user
  end

  test "concurrent joins do not exceed max_members" do
    creator = user_fixture()
    joiners = [user_fixture(), user_fixture()]

    {:ok, room} =
      Chat.create_room(
        %{name: "Tiny #{System.unique_integer([:positive])}", max_members: 2},
        creator.id
      )

    tasks =
      Enum.map(joiners, fn user -> Task.async(fn -> Chat.join_room(room.id, user.id) end) end)

    results = Task.await_many(tasks, 5_000)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &match?({:error, :room_full}, &1)) == 1
    assert Chat.room_member_count(room.id) == 2
  end
end
