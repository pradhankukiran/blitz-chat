defmodule BlitzChat.Accounts do
  import Ecto.Query
  alias BlitzChat.Repo
  alias BlitzChat.Accounts.User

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

  @doc false
  # Used by tests and seeds that need a quick user; requires password.
  def create_user(attrs) do
    register_user(attrs)
  end
end
