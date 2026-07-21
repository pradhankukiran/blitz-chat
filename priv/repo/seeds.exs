alias BlitzChat.Accounts
alias BlitzChat.Chat
alias BlitzChat.Chat.Room

# Demo password for local development only. Documented in README.
# Never use these credentials in a real deployment.
demo_password = "password123"

ensure_user = fn attrs ->
  case Accounts.get_user_by_username(attrs.username) do
    nil ->
      case Accounts.register_user(attrs) do
        {:ok, user} -> user
        {:error, cs} -> raise "seed user failed: #{inspect(cs.errors)}"
      end

    user ->
      user
  end
end

ensure_room = fn name, description, creator_id ->
  case Chat.get_room_by_slug(Slug.slugify(name)) do
    nil ->
      case Chat.create_room(%{name: name, description: description}, creator_id) do
        {:ok, room} -> room
        {:error, cs} -> raise "seed room failed: #{inspect(cs.errors)}"
      end

    %Room{} = room ->
      room
  end
end

alice =
  ensure_user.(%{
    username: "alice",
    display_name: "Alice Chen",
    password: demo_password
  })

{:ok, _alice} = Accounts.promote_admin(alice)

_bob =
  ensure_user.(%{
    username: "bob",
    display_name: "Bob Martinez",
    password: demo_password
  })

_charlie =
  ensure_user.(%{
    username: "charlie",
    display_name: "Charlie Park",
    password: demo_password
  })

for {name, desc} <- [
      {"General", "General discussion for the team"},
      {"Engineering", "Technical discussions and code reviews"},
      {"Random", "Off-topic conversations and fun stuff"}
    ] do
  ensure_room.(name, desc, alice.id)
end

IO.puts("""
Seeds complete.
  Demo users (local only): alice, bob, charlie
  Password for all: #{demo_password}
  Admin: alice
""")
