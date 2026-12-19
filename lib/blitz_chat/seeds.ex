defmodule BlitzChat.Seeds do
  @moduledoc """
  Idempotent production seed data: default rooms and welcome messages.
  """
  alias BlitzChat.{Accounts, Chat}

  @rooms [
    {"General", "General discussion for everyone",
     "Welcome to General! Introduce yourself and say hello."},
    {"Engineering", "Technical discussions, architecture, and code reviews",
     "Welcome to Engineering! Share what you are building or debugging."},
    {"Random", "Off-topic conversations and fun stuff",
     "Welcome to Random! Drop something fun for the room."}
  ]

  def run do
    system_user = ensure_system_user()
    ensure_admin_from_env()

    for {name, description, welcome} <- @rooms do
      room = ensure_room(name, description, system_user.id)
      ensure_welcome_message(room, system_user.id, welcome)
    end

    :ok
  end

  defp ensure_system_user do
    case Accounts.get_user_by_username("blitzbot") do
      nil ->
        {:ok, user} =
          Accounts.register_user(%{
            username: "blitzbot",
            display_name: "BlitzChat",
            password: :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
          })

        user

      user ->
        user
    end
  end

  defp ensure_admin_from_env do
    with username when is_binary(username) and username != "" <- System.get_env("ADMIN_USERNAME"),
         username <- String.downcase(username) do
      case Accounts.get_user_by_username(username) do
        %Accounts.User{} = user ->
          if user.admin, do: :ok, else: promote_admin!(user)

        nil ->
          case System.get_env("ADMIN_PASSWORD") do
            password when is_binary(password) and byte_size(password) >= 8 ->
              attrs = %{
                username: username,
                display_name: String.capitalize(username),
                password: password
              }

              case Accounts.register_user(attrs) do
                {:ok, user} -> promote_admin!(user)
                {:error, changeset} -> raise "admin seed failed: #{inspect(changeset.errors)}"
              end

            _ ->
              :ok
          end
      end
    else
      _ -> :ok
    end
  end

  defp promote_admin!(user) do
    case Accounts.promote_admin(user) do
      {:ok, admin} -> admin
      {:error, changeset} -> raise "admin promotion failed: #{inspect(changeset.errors)}"
    end
  end

  defp ensure_room(name, description, creator_id) do
    slug = Slug.slugify(name)

    case Chat.get_room_by_slug(slug) do
      %Chat.Room{} = room ->
        room

      nil ->
        case Chat.create_room(%{name: name, description: description}, creator_id) do
          {:ok, room} -> room
          {:error, changeset} -> raise "seed room failed: #{inspect(changeset.errors)}"
        end
    end
  end

  defp ensure_welcome_message(room, system_user_id, body) do
    if Chat.room_stats(room.id).message_count == 0 do
      {:ok, _message} = Chat.create_message(%{body: body}, room.id, system_user_id)
    end
  end
end
