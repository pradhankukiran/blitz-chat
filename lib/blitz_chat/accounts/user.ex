defmodule BlitzChat.Accounts.User do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "users" do
    field :username, :string
    field :display_name, :string
    field :avatar_url, :string
    field :admin, :boolean, default: false
    field :hashed_password, :string, redact: true
    field :password, :string, virtual: true, redact: true

    timestamps(type: :utc_datetime_usec)
  end

  @doc """
  Registration changeset. Requires username, display_name, and password.
  """
  def registration_changeset(user, attrs) do
    user
    |> cast(attrs, [:username, :display_name, :avatar_url, :password])
    |> validate_required([:username, :display_name, :password])
    |> validate_username()
    |> validate_length(:display_name, max: 100)
    |> validate_password()
    |> unique_constraint(:username)
  end

  @doc """
  Profile-only changeset (no password). Kept for non-auth updates.
  """
  def changeset(user, attrs) do
    user
    |> cast(attrs, [:username, :display_name, :avatar_url])
    |> validate_required([:username, :display_name])
    |> validate_username()
    |> validate_length(:display_name, max: 100)
    |> unique_constraint(:username)
  end

  def password_changeset(user, attrs) do
    user
    |> cast(attrs, [:password])
    |> validate_required([:password])
    |> validate_password()
  end

  def admin_changeset(user, attrs) do
    user
    |> cast(attrs, [:admin])
    |> validate_required([:admin])
  end

  def valid_password?(%__MODULE__{hashed_password: hashed}, password)
      when is_binary(hashed) and byte_size(hashed) > 0 and is_binary(password) and
             password != "" do
    Bcrypt.verify_pass(password, hashed)
  end

  def valid_password?(_, _) do
    Bcrypt.no_user_verify()
    false
  end

  defp validate_username(changeset) do
    changeset
    |> validate_length(:username, min: 1, max: 30)
    |> validate_format(:username, ~r/^[a-z0-9_]+$/,
      message: "only lowercase letters, numbers, and underscores"
    )
    |> update_change(:username, fn
      username when is_binary(username) -> String.downcase(username)
      other -> other
    end)
  end

  defp validate_password(changeset) do
    changeset
    |> validate_length(:password, min: 8, max: 72)
    |> maybe_hash_password()
  end

  defp maybe_hash_password(changeset) do
    password = get_change(changeset, :password)

    if password && changeset.valid? do
      changeset
      |> put_change(:hashed_password, Bcrypt.hash_pwd_salt(password))
      |> delete_change(:password)
    else
      changeset
    end
  end
end
