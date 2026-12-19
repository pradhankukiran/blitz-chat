defmodule BlitzChat.SeedsTest do
  use BlitzChat.DataCase, async: false

  alias BlitzChat.{Accounts, Chat, Seeds}

  test "seeds default rooms and welcome messages idempotently" do
    assert :ok = Seeds.run()
    assert :ok = Seeds.run()

    names = Chat.list_rooms() |> Enum.map(& &1.name)
    assert "General" in names
    assert "Engineering" in names
    assert "Random" in names

    for name <- ["General", "Engineering", "Random"] do
      room = Chat.get_room_by_slug!(Slug.slugify(name))
      assert Chat.room_stats(room.id).message_count == 1
    end

    assert Accounts.get_user_by_username("blitzbot")
  end
end
