defmodule BlitzChat.AccountsTest do
  use BlitzChat.DataCase, async: true

  alias BlitzChat.Accounts

  describe "register_user/1" do
    test "creates a user with a hashed password" do
      assert {:ok, user} =
               Accounts.register_user(%{
                 username: "newuser",
                 display_name: "New User",
                 password: "password123"
               })

      assert user.username == "newuser"
      assert is_binary(user.hashed_password)
      assert user.hashed_password != "password123"
      assert is_nil(user.password)
    end

    test "rejects short passwords" do
      assert {:error, cs} =
               Accounts.register_user(%{
                 username: "shortpw",
                 display_name: "Short",
                 password: "short"
               })

      assert %{password: _} = errors_on(cs)
    end

    test "rejects invalid usernames" do
      assert {:error, cs} =
               Accounts.register_user(%{
                 username: "Bad-Name",
                 display_name: "X",
                 password: "password123"
               })

      assert %{username: _} = errors_on(cs)
    end
  end

  describe "authenticate_user/2" do
    setup do
      {:ok, user} =
        Accounts.register_user(%{
          username: "authme",
          display_name: "Auth Me",
          password: "password123"
        })

      %{user: user}
    end

    test "returns ok for valid credentials", %{user: user} do
      assert {:ok, authed} = Accounts.authenticate_user("authme", "password123")
      assert authed.id == user.id
    end

    test "returns error for wrong password" do
      assert :error = Accounts.authenticate_user("authme", "wrong-password")
    end

    test "returns error for unknown user" do
      assert :error = Accounts.authenticate_user("nobody", "password123")
    end
  end
end
