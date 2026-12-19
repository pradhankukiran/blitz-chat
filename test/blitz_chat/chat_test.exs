defmodule BlitzChat.ChatTest do
  use BlitzChat.DataCase, async: true

  alias BlitzChat.Accounts
  alias BlitzChat.Chat
  alias BlitzChat.Chat.{Message, Room}

  defp user_fixture(attrs \\ %{}) do
    defaults = %{
      username: "u#{System.unique_integer([:positive])}",
      display_name: "Test User",
      password: "password123"
    }

    {:ok, user} = Accounts.create_user(Map.merge(defaults, attrs))
    user
  end

  defp room_fixture(%Accounts.User{id: creator_id}, attrs \\ %{}) do
    defaults = %{name: "Room #{System.unique_integer([:positive])}"}
    {:ok, room} = Chat.create_room(Map.merge(defaults, attrs), creator_id)
    room
  end

  describe "create_room/2" do
    test "sets created_by from explicit arg, not from attrs (no mass-assignment)" do
      creator = user_fixture()
      attacker = user_fixture()

      {:ok, room} =
        Chat.create_room(%{name: "General", created_by: attacker.id}, creator.id)

      assert room.created_by == creator.id
    end

    test "retries with random slug suffix on collision" do
      creator = user_fixture()
      {:ok, a} = Chat.create_room(%{name: "General"}, creator.id)
      {:ok, b} = Chat.create_room(%{name: "General"}, creator.id)

      assert a.slug == "general"
      assert b.slug =~ ~r/^general-/
      refute a.slug == b.slug
    end

    test "validates name required and max 100 chars" do
      creator = user_fixture()
      assert {:error, cs} = Chat.create_room(%{name: ""}, creator.id)
      assert %{name: _} = errors_on(cs)

      long_name = String.duplicate("a", 101)
      assert {:error, cs} = Chat.create_room(%{name: long_name}, creator.id)
      assert %{name: _} = errors_on(cs)
    end

    test "rejects names that cannot produce a slug" do
      creator = user_fixture()
      assert {:error, cs} = Chat.create_room(%{name: "!!!"}, creator.id)
      assert %{name: _} = errors_on(cs)
    end
  end

  describe "list_rooms/1" do
    test "returns only non-archived rooms" do
      creator = user_fixture()
      {:ok, active} = Chat.create_room(%{name: "Active"}, creator.id)
      {:ok, archived} = Chat.create_room(%{name: "Old"}, creator.id)
      {:ok, _} = Chat.archive_room(archived)

      ids = Chat.list_rooms() |> Enum.map(& &1.id)
      assert active.id in ids
      refute archived.id in ids
    end

    test "caps limit to 100" do
      creator = user_fixture()
      for i <- 1..5, do: room_fixture(creator, %{name: "Room #{i}"})

      assert length(Chat.list_rooms(limit: 1_000_000)) <= 100
    end
  end

  describe "create_message/3" do
    test "sets room_id and user_id explicitly (no mass-assignment)" do
      creator = user_fixture()
      attacker = user_fixture()
      room = room_fixture(creator)

      {:ok, msg} =
        Chat.create_message(
          %{body: "hello", room_id: "00000000-0000-0000-0000-000000000001", user_id: attacker.id},
          room.id,
          creator.id
        )

      assert msg.room_id == room.id
      assert msg.user_id == creator.id
    end

    test "validates body length 1..5000" do
      creator = user_fixture()
      room = room_fixture(creator)

      assert {:error, cs} = Chat.create_message(%{body: ""}, room.id, creator.id)
      assert %{body: _} = errors_on(cs)

      assert {:error, cs} =
               Chat.create_message(%{body: String.duplicate("x", 5001)}, room.id, creator.id)

      assert %{body: _} = errors_on(cs)
    end

    test "preloads user on success" do
      creator = user_fixture()
      room = room_fixture(creator)

      {:ok, %Message{user: %Accounts.User{}} = msg} =
        Chat.create_message(%{body: "hi"}, room.id, creator.id)

      assert msg.user.id == creator.id
    end
  end

  describe "update_message/4 and delete_message/3" do
    test "author can edit and delete a message" do
      author = user_fixture()
      other = user_fixture()
      room = room_fixture(author)
      {:ok, message} = Chat.create_message(%{body: "original"}, room.id, author.id)

      assert {:ok, updated} = Chat.update_message(message.id, author.id, %{body: "edited"})
      assert updated.body == "edited"
      assert updated.edited_at != nil

      assert {:error, :forbidden} = Chat.update_message(message.id, other.id, %{body: "nope"})
      assert {:error, :forbidden} = Chat.delete_message(message.id, other.id)

      assert {:ok, _} = Chat.delete_message(message.id, author.id)
      assert Chat.get_message(message.id) == nil
    end
  end

  describe "search_messages/3" do
    test "finds messages using Postgres full-text search" do
      creator = user_fixture()
      room = room_fixture(creator)
      {:ok, _} = Chat.create_message(%{body: "deploying elixir services"}, room.id, creator.id)
      {:ok, _} = Chat.create_message(%{body: "unrelated banana message"}, room.id, creator.id)

      results = Chat.search_messages(room.id, "elixir")
      assert Enum.any?(results, &(&1.body =~ "elixir"))
      refute Enum.any?(results, &(&1.body =~ "banana"))
    end
  end

  describe "create_message/4 with attachments" do
    test "persists and preloads attachments" do
      creator = user_fixture()
      room = room_fixture(creator)

      {:ok, message} =
        Chat.create_message(
          %{body: "see attached"},
          room.id,
          creator.id,
          [
            %{
              filename: "notes.txt",
              content_type: "text/plain",
              size: 12,
              url: "/uploads/notes.txt"
            }
          ]
        )

      assert length(message.attachments) == 1
      assert hd(message.attachments).filename == "notes.txt"
    end
  end

  describe "room stats and recent messages" do
    test "list_rooms_with_stats includes counts and last activity" do
      creator = user_fixture()
      room = room_fixture(creator)
      {:ok, message} = Chat.create_message(%{body: "latest"}, room.id, creator.id)

      card = Enum.find(Chat.list_rooms_with_stats(), &(&1.id == room.id))
      assert card.message_count == 1
      assert card.last_message_at == message.inserted_at

      assert [recent] = Enum.filter(Chat.list_recent_messages(10), &(&1.id == message.id))
      assert recent.room.id == room.id
      assert recent.user.id == creator.id
    end
  end

  describe "list_messages/2" do
    test "caps limit to 100 and orders ASC by inserted_at" do
      creator = user_fixture()
      room = room_fixture(creator)

      for i <- 1..5 do
        {:ok, _} = Chat.create_message(%{body: "m#{i}"}, room.id, creator.id)
      end

      messages = Chat.list_messages(room.id, limit: 1_000_000)
      assert length(messages) <= 100

      assert messages ==
               Enum.sort(messages, &(DateTime.compare(&1.inserted_at, &2.inserted_at) != :gt))
    end

    test "respects :before cutoff" do
      creator = user_fixture()
      room = room_fixture(creator)

      {:ok, m1} = Chat.create_message(%{body: "1"}, room.id, creator.id)
      Process.sleep(1)
      {:ok, _m2} = Chat.create_message(%{body: "2"}, room.id, creator.id)

      older = Chat.list_messages(room.id, before: m1.inserted_at)
      assert older == []
    end
  end

  describe "join_room/2" do
    test "creates a membership, second call is idempotent (on_conflict :nothing)" do
      creator = user_fixture()
      member = user_fixture()
      room = room_fixture(creator)

      # Creator is auto-joined on room create.
      assert Chat.member?(room.id, creator.id)
      assert {:ok, _m1} = Chat.join_room(room.id, member.id)
      assert {:ok, _m2} = Chat.join_room(room.id, member.id)
      assert Chat.room_member_count(room.id) == 2
    end

    test "rejects join when room is at max_members" do
      creator = user_fixture()
      {:ok, room} = Chat.create_room(%{name: "Tiny", max_members: 1}, creator.id)
      outsider = user_fixture()

      assert {:error, :room_full} = Chat.join_room(room.id, outsider.id)
    end

    test "rejects join and access for archived rooms" do
      creator = user_fixture()
      room = room_fixture(creator)
      {:ok, room} = Chat.archive_room(room)
      outsider = user_fixture()

      assert {:error, :archived} = Chat.join_room(room.id, outsider.id)
      assert {:error, :archived} = Chat.ensure_can_access_room(room, outsider.id)
    end

    test "ensure_can_access_room open-joins a new member" do
      creator = user_fixture()
      room = room_fixture(creator)
      outsider = user_fixture()

      assert :ok = Chat.ensure_can_access_room(room, outsider.id)
      assert Chat.member?(room.id, outsider.id)
    end

    test "ensure_can_read_room allows reading without joining" do
      creator = user_fixture()
      room = room_fixture(creator)
      outsider = user_fixture()

      assert :ok = Chat.ensure_can_read_room(room, outsider.id)
      refute Chat.member?(room.id, outsider.id)
    end

    test "ensure_can_read_room rejects archived and full rooms" do
      creator = user_fixture()
      room = room_fixture(creator)
      outsider = user_fixture()
      {:ok, archived} = Chat.archive_room(room)

      assert {:error, :archived} = Chat.ensure_can_read_room(archived, outsider.id)

      {:ok, full} =
        Chat.create_room(
          %{name: "Full #{System.unique_integer([:positive])}", max_members: 1},
          creator.id
        )

      assert {:error, :room_full} = Chat.ensure_can_read_room(full, outsider.id)
    end
  end

  describe "get_room/1 and get_room_by_slug/1 (non-raising)" do
    test "returns nil on missing id" do
      assert Chat.get_room("00000000-0000-0000-0000-000000000000") == nil
    end

    test "returns nil on invalid uuid" do
      assert Chat.get_room("not-a-uuid") == nil
    end

    test "returns nil on missing slug" do
      assert Chat.get_room_by_slug("does-not-exist") == nil
    end

    test "returns the room when found" do
      creator = user_fixture()
      room = room_fixture(creator, %{name: "FindMe"})
      expected_id = room.id
      assert %Room{id: ^expected_id} = Chat.get_room(room.id)
      assert %Room{id: ^expected_id} = Chat.get_room_by_slug("findme")
    end
  end
end
