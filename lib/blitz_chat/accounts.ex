defmodule BlitzChat.Accounts do
  import Ecto.Query
  alias BlitzChat.Repo
  alias BlitzChat.Accounts.{User, Workspace, WorkspaceMember}

  def get_user!(id), do: Repo.get!(User, id)

  def get_user(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> Repo.get(User, uuid)
      :error -> nil
    end
  end

  def get_user(_), do: nil

  @doc """
  Creates an anonymous guest account for visitors using the app without login.
  """
  def create_guest_user do
    create_guest_user(3)
  end

  def create_guest_user! do
    case create_guest_user() do
      {:ok, user} -> user
      {:error, changeset} -> raise "could not create guest user: #{inspect(changeset.errors)}"
    end
  end

  @guest_adjectives ~w(
    amber brave bright calm clever cosmic curious daring eager friendly gentle golden
    happy jolly keen lively lucky mellow merry noble quick quiet rapid silver sunny swift
    tidy vivid warm wild wise
  )
  @guest_animals ~w(
    badger bear beaver bison cardinal cheetah dolphin eagle falcon ferret finch fox
    gecko heron koala lemur lynx magpie marten otter owl panda parrot penguin
    quail rabbit raven robin seal sparrow tiger toucan whale wolf wren
  )

  defp create_guest_user(attempts_left) do
    adjective = Enum.random(@guest_adjectives)
    animal = Enum.random(@guest_animals)
    suffix = :crypto.strong_rand_bytes(2) |> Base.encode16(case: :lower)

    attrs = %{
      username: "#{adjective}_#{animal}_#{suffix}",
      display_name: "#{String.capitalize(adjective)} #{String.capitalize(animal)}",
      password: :crypto.strong_rand_bytes(24) |> Base.url_encode64(padding: false)
    }

    case register_user(attrs) do
      {:ok, user} ->
        {:ok, user}

      {:error, changeset} when attempts_left > 1 ->
        if Keyword.has_key?(changeset.errors, :username) do
          create_guest_user(attempts_left - 1)
        else
          {:error, changeset}
        end

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  def get_user_by_username(username) when is_binary(username) do
    Repo.get_by(User, username: String.downcase(username))
  end

  def list_users(opts \\ []) do
    limit = opts |> Keyword.get(:limit, 50) |> min(100) |> max(1)
    offset = opts |> Keyword.get(:offset, 0) |> max(0)

    from(u in User, order_by: [asc: u.username], limit: ^limit, offset: ^offset)
    |> Repo.all()
  end

  @doc """
  Registers a user with a password. Prefer this over create_user/1.
  """
  def register_user(attrs) do
    %User{}
    |> User.registration_changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Authenticates by username and password.

  Returns `{:ok, user}` or `:error`. Always runs a dummy hash check on
  unknown users to reduce timing attacks.
  """
  def authenticate_user(username, password)
      when is_binary(username) and is_binary(password) do
    user = get_user_by_username(username)

    if User.valid_password?(user, password) do
      {:ok, user}
    else
      :error
    end
  end

  def authenticate_user(_, _), do: :error

  def promote_admin(%User{} = user) do
    user
    |> User.admin_changeset(%{admin: true})
    |> Repo.update()
  end

  def update_display_name(%User{} = user, display_name) do
    user
    |> User.changeset(%{display_name: display_name})
    |> Repo.update()
  end

  # Workspaces

  def ensure_personal_workspace(%User{} = user) do
    case list_workspaces(user.id) do
      [] ->
        case create_workspace("#{user.display_name}'s Workspace", user.id) do
          {:ok, workspace} -> {:ok, workspace}
          {:error, reason} -> {:error, reason}
        end

      workspaces ->
        {:ok, hd(workspaces)}
    end
  end

  def list_workspaces(user_id) do
    from(w in Workspace,
      join: m in WorkspaceMember,
      on: m.workspace_id == w.id,
      where: m.user_id == ^user_id,
      order_by: [asc: w.inserted_at],
      select: %{id: w.id, name: w.name, slug: w.slug, role: m.role}
    )
    |> Repo.all()
  end

  def create_workspace(name, owner_id) when is_binary(name) do
    name = String.trim(name)

    if name == "" do
      {:error, :invalid_name}
    else
      slug = unique_workspace_slug(Slug.slugify(name) || "workspace")

      Repo.transaction(fn ->
        workspace =
          case %Workspace{created_by: owner_id}
               |> Workspace.changeset(%{name: name, slug: slug})
               |> Repo.insert() do
            {:ok, workspace} -> workspace
            {:error, changeset} -> Repo.rollback(changeset)
          end

        case %WorkspaceMember{}
             |> WorkspaceMember.changeset(%{
               workspace_id: workspace.id,
               user_id: owner_id,
               role: "owner"
             })
             |> Repo.insert() do
          {:ok, _member} -> workspace
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)
    end
  end

  def list_workspace_members(workspace_id) do
    from(m in WorkspaceMember,
      where: m.workspace_id == ^workspace_id,
      join: u in assoc(m, :user),
      order_by: [asc: m.inserted_at],
      select: %{
        id: m.id,
        role: m.role,
        user_id: u.id,
        username: u.username,
        display_name: u.display_name
      }
    )
    |> Repo.all()
  end

  def workspace_role(workspace_id, user_id) do
    from(m in WorkspaceMember,
      where: m.workspace_id == ^workspace_id and m.user_id == ^user_id,
      select: m.role
    )
    |> Repo.one()
  end

  def add_workspace_member(workspace_id, username, role, actor_id) do
    actor_role = workspace_role(workspace_id, actor_id)

    cond do
      actor_role not in ~w(owner admin) ->
        {:error, :forbidden}

      role not in ~w(owner admin member) ->
        {:error, :invalid_role}

      true ->
        case get_user_by_username(username) do
          nil ->
            {:error, :user_not_found}

          user ->
            %WorkspaceMember{}
            |> WorkspaceMember.changeset(%{
              workspace_id: workspace_id,
              user_id: user.id,
              role: role
            })
            |> Repo.insert(
              on_conflict: {:replace, [:role]},
              conflict_target: [:workspace_id, :user_id]
            )
        end
    end
  end

  defp unique_workspace_slug(base) do
    if Repo.get_by(Workspace, slug: base) do
      suffix = :crypto.strong_rand_bytes(2) |> Base.encode16(case: :lower)
      "#{base}-#{suffix}"
    else
      base
    end
  end

  @doc false
  # Used by tests and seeds that need a quick user; requires password.
  def create_user(attrs) do
    register_user(attrs)
  end
end
