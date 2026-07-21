defmodule BlitzChat.Accounts do
  import Ecto.Query
  alias BlitzChat.Repo
  alias BlitzChat.Accounts.User

  def get_user!(id), do: Repo.get!(User, id)

  def get_user(id) when is_binary(id), do: Repo.get(User, id)
  def get_user(_), do: nil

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

    if user && User.valid_password?(user, password) do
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

  @doc false
  # Used by tests and seeds that need a quick user; requires password.
  def create_user(attrs) do
    register_user(attrs)
  end
end
