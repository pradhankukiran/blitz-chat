defmodule BlitzChat.Chat do
  import Ecto.Query
  alias BlitzChat.Repo
  alias BlitzChat.Chat.{Room, Message, RoomMembership, Attachment}

  # Rooms

  @max_list_limit 100
  @default_list_limit 50

  def list_rooms(opts \\ []) do
    {limit, offset} = paginate(opts)

    from(r in Room,
      where: r.is_archived == false,
      order_by: [asc: r.name],
      limit: ^limit,
      offset: ^offset
    )
    |> Repo.all()
  end

  def get_room!(id), do: Repo.get!(Room, id)

  def get_room_by_slug!(slug), do: Repo.get_by!(Room, slug: slug)

  def get_room(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(Room, uuid)
      :error -> nil
    end
  end

  def get_room(_), do: nil

  def get_room_by_slug(slug) when is_binary(slug), do: Repo.get_by(Room, slug: slug)
  def get_room_by_slug(_), do: nil

  def create_room(attrs, created_by \\ nil) do
    do_create_room(attrs, created_by, 0)
  end

  defp do_create_room(attrs, created_by, attempt) do
    changeset =
      %Room{created_by: created_by}
      |> Room.changeset(attrs)
      |> suffix_slug(attempt)

    case Repo.insert(changeset) do
      {:ok, room} ->
        if created_by do
          # Creator becomes an admin member of the new room.
          _ = join_room(room.id, created_by, role: "admin")
        end

        {:ok, room}

      {:error, %Ecto.Changeset{errors: errors}} = err ->
        if attempt < 3 and Keyword.has_key?(errors, :slug) do
          do_create_room(attrs, created_by, attempt + 1)
        else
          err
        end
    end
  end

  defp suffix_slug(changeset, 0), do: changeset

  defp suffix_slug(changeset, _attempt) do
    case Ecto.Changeset.get_change(changeset, :slug) do
      nil ->
        changeset

      slug ->
        suffix = :crypto.strong_rand_bytes(3) |> Base.url_encode64(padding: false)
        Ecto.Changeset.put_change(changeset, :slug, "#{slug}-#{suffix}")
    end
  end

  def archive_room(%Room{} = room) do
    room
    |> Ecto.Changeset.change(is_archived: true)
    |> Repo.update()
  end

  def update_room(%Room{} = room, attrs) do
    room
    |> Room.changeset(attrs)
    |> Repo.update()
  end

  def delete_room(%Room{} = room) do
    Repo.delete(room)
  end

  def list_rooms_with_stats(opts \\ []) do
    rooms = list_rooms(opts)
    ids = Enum.map(rooms, & &1.id)

    stats =
      if ids == [] do
        %{}
      else
        from(m in Message,
          where: m.room_id in ^ids,
          group_by: m.room_id,
          select: {m.room_id, count(m.id), max(m.inserted_at)}
        )
        |> Repo.all()
        |> Map.new(fn {room_id, count, last_at} ->
          {room_id, %{message_count: count, last_message_at: last_at}}
        end)
      end

    Enum.map(rooms, fn room ->
      stat = Map.get(stats, room.id, %{message_count: 0, last_message_at: nil})

      %{
        id: room.id,
        name: room.name,
        slug: room.slug,
        description: room.description,
        max_members: room.max_members,
        is_archived: room.is_archived,
        created_by: room.created_by,
        message_count: stat.message_count,
        last_message_at: stat.last_message_at
      }
    end)
  end

  def room_card(room, overrides \\ %{}) do
    Map.merge(
      %{
        id: room.id,
        name: room.name,
        slug: room.slug,
        description: room.description,
        max_members: room.max_members,
        is_archived: room.is_archived,
        created_by: room.created_by,
        message_count: 0,
        last_message_at: nil
      },
      overrides
    )
  end

  def room_stats(room_id) do
    from(m in Message,
      where: m.room_id == ^room_id,
      select: %{message_count: count(m.id), last_message_at: max(m.inserted_at)}
    )
    |> Repo.one()
  end

  # Messages

  def list_messages(room_id, opts \\ []) do
    {limit, _offset} = paginate(opts)
    before = Keyword.get(opts, :before)

    query =
      from m in Message,
        where: m.room_id == ^room_id,
        order_by: [desc: m.inserted_at],
        limit: ^limit,
        preload: [:user, :attachments]

    query =
      if before do
        from m in query, where: m.inserted_at < ^before
      else
        query
      end

    query
    |> Repo.all()
    |> Enum.reverse()
  end

  def create_message(attrs, room_id, user_id), do: create_message(attrs, room_id, user_id, [])

  def create_message(attrs, room_id, user_id, attachments) do
    attachment_changesets =
      Enum.map(attachments, fn attachment ->
        Attachment.changeset(%Attachment{}, attachment)
      end)

    Repo.transaction(fn ->
      case attachment_changesets do
        list ->
          if Enum.any?(list, &(not &1.valid?)) do
            Repo.rollback(Enum.find(list, &(not &1.valid?)))
          end
      end

      message =
        %Message{room_id: room_id, user_id: user_id}
        |> Message.changeset(attrs)
        |> Repo.insert()
        |> case do
          {:ok, message} -> message
          {:error, changeset} -> Repo.rollback(changeset)
        end

      for changeset <- attachment_changesets do
        changeset
        |> Ecto.Changeset.put_change(:message_id, message.id)
        |> Repo.insert()
        |> case do
          {:ok, _attachment} -> :ok
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end

      Repo.preload(message, [:user, :attachments])
    end)
    |> case do
      {:ok, message} -> {:ok, message}
      {:error, reason} -> {:error, reason}
    end
  end

  def search_messages(room_id, query, opts \\ []) do
    {limit, _offset} = paginate(opts)

    from(m in Message,
      where: m.room_id == ^room_id,
      where:
        fragment(
          "to_tsvector('english', ?) @@ websearch_to_tsquery('english', ?)",
          m.body,
          ^query
        ),
      order_by: [desc: m.inserted_at],
      limit: ^limit,
      preload: [:user, :attachments]
    )
    |> Repo.all()
    |> Enum.reverse()
  end

  def update_message(message_id, user_id, attrs, opts \\ []) do
    with %Message{} = message <- get_message(message_id),
         :ok <- authorize_message_change(message, user_id, opts) do
      message
      |> Message.update_changeset(attrs)
      |> Repo.update()
      |> case do
        {:ok, updated} -> {:ok, Repo.preload(updated, [:user, :attachments])}
        error -> error
      end
    else
      nil -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  def delete_message(message_id, user_id, opts \\ []) do
    with %Message{} = message <- get_message(message_id),
         :ok <- authorize_message_change(message, user_id, opts) do
      Repo.delete(message)
    else
      nil -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  def get_message(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} ->
        case Repo.get(Message, uuid) do
          nil -> nil
          message -> Repo.preload(message, [:user, :attachments])
        end

      :error ->
        nil
    end
  end

  def get_message(_), do: nil

  defp authorize_message_change(message, user_id, opts) do
    if message.user_id == user_id or Keyword.get(opts, :admin, false) do
      :ok
    else
      {:error, :forbidden}
    end
  end

  def list_recent_messages(limit \\ 5) do
    from(m in Message,
      order_by: [desc: m.inserted_at],
      limit: ^limit,
      preload: [:user, :room, :attachments]
    )
    |> Repo.all()
  end

  # Memberships

  def member?(room_id, user_id) when is_binary(room_id) and is_binary(user_id) do
    from(m in RoomMembership,
      where: m.room_id == ^room_id and m.user_id == ^user_id,
      select: count(m.id)
    )
    |> Repo.one()
    |> Kernel.>(0)
  end

  def member?(_, _), do: false

  @doc """
  Open-join: ensure the user is a room member.

  - Already a member → `:ok`
  - Archived room → `{:error, :archived}`
  - At capacity → `{:error, :room_full}`
  - Missing room → `{:error, :not_found}`
  - Otherwise joins as member → `:ok`
  """
  def ensure_can_access_room(%Room{is_archived: true}, _user_id), do: {:error, :archived}

  def ensure_can_access_room(%Room{id: room_id}, user_id) when is_binary(user_id) do
    if member?(room_id, user_id) do
      :ok
    else
      case join_room(room_id, user_id) do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end

  def ensure_can_access_room(nil, _), do: {:error, :not_found}
  def ensure_can_access_room(_, _), do: {:error, :not_found}

  @doc """
  Checks whether a user may read an existing room without creating a membership.

  - Archived room → `{:error, :archived}`
  - Existing member → `:ok`
  - Non-member while room has capacity → `:ok`
  - Room at capacity → `{:error, :room_full}`
  """
  def ensure_can_read_room(%Room{is_archived: true}, _user_id), do: {:error, :archived}

  def ensure_can_read_room(%Room{id: room_id, max_members: max_members}, user_id)
      when is_binary(user_id) do
    cond do
      member?(room_id, user_id) -> :ok
      room_member_count(room_id) < max_members -> :ok
      true -> {:error, :room_full}
    end
  end

  def ensure_can_read_room(nil, _), do: {:error, :not_found}
  def ensure_can_read_room(_, _), do: {:error, :not_found}

  def join_room(room_id, user_id, opts \\ []) do
    role = Keyword.get(opts, :role, "member")

    with {:ok, uuid} <- Ecto.UUID.cast(room_id) do
      Repo.transaction(fn ->
        case Repo.one(from(r in Room, where: r.id == ^uuid, lock: "FOR UPDATE")) do
          nil ->
            Repo.rollback(:not_found)

          %Room{is_archived: true} ->
            Repo.rollback(:archived)

          %Room{} = room ->
            case Repo.get_by(RoomMembership, room_id: room.id, user_id: user_id) do
              %RoomMembership{} = membership ->
                membership

              nil ->
                if room_member_count(room.id) >= room.max_members do
                  Repo.rollback(:room_full)
                else
                  %RoomMembership{room_id: room.id, user_id: user_id}
                  |> RoomMembership.changeset(%{role: role})
                  |> Repo.insert()
                  |> case do
                    {:ok, membership} -> membership
                    {:error, changeset} -> Repo.rollback(changeset)
                  end
                end
            end
        end
      end)
    else
      :error -> {:error, :not_found}
    end
  end

  def leave_room(room_id, user_id) do
    from(m in RoomMembership, where: m.room_id == ^room_id and m.user_id == ^user_id)
    |> Repo.delete_all()
  end

  def list_room_members(room_id, opts \\ []) do
    {limit, offset} = paginate(opts)

    from(m in RoomMembership,
      where: m.room_id == ^room_id,
      join: u in assoc(m, :user),
      select: u,
      limit: ^limit,
      offset: ^offset
    )
    |> Repo.all()
  end

  def room_member_count(room_id) do
    from(m in RoomMembership, where: m.room_id == ^room_id, select: count())
    |> Repo.one()
  end

  def message_count do
    from(m in Message, select: count()) |> Repo.one()
  end

  defp paginate(opts) do
    limit =
      opts
      |> Keyword.get(:limit, @default_list_limit)
      |> min(@max_list_limit)
      |> max(1)

    offset = opts |> Keyword.get(:offset, 0) |> max(0)
    {limit, offset}
  end
end
