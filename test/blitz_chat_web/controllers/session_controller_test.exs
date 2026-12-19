defmodule BlitzChatWeb.SessionControllerTest do
  use BlitzChatWeb.ConnCase, async: true

  alias BlitzChat.Accounts

  setup do
    {:ok, user} =
      Accounts.register_user(%{
        username: "loginuser",
        display_name: "Login User",
        password: "password123"
      })

    %{user: user}
  end

  test "GET /login redirects directly to the lobby", %{conn: conn} do
    conn = get(conn, ~p"/login")
    assert redirected_to(conn) == ~p"/"
  end

  test "GET /register redirects directly to the lobby", %{conn: conn} do
    conn = get(conn, ~p"/register")
    assert redirected_to(conn) == ~p"/"
  end

  test "POST /login with valid credentials sets session", %{conn: conn, user: user} do
    conn =
      post(conn, ~p"/login", %{
        "username" => "loginuser",
        "password" => "password123"
      })

    assert redirected_to(conn) == ~p"/"
    assert get_session(conn, :current_user_id) == user.id
  end

  test "POST /login with wrong password does not set user session", %{conn: conn, user: user} do
    conn =
      post(conn, ~p"/login", %{
        "username" => "loginuser",
        "password" => "nope-nope"
      })

    assert html_response(conn, 200) =~ "Invalid username or password"
    refute get_session(conn, :current_user_id) == user.id
  end

  test "POST /register creates user and signs in", %{conn: conn} do
    conn =
      post(conn, ~p"/register", %{
        "username" => "newbie",
        "display_name" => "Newbie",
        "password" => "password123"
      })

    assert redirected_to(conn) == ~p"/"
    assert get_session(conn, :current_user_id)
    assert Accounts.get_user_by_username("newbie")
  end

  test "POST /register with short password shows error", %{conn: conn} do
    conn =
      post(conn, ~p"/register", %{
        "username" => "shorty",
        "display_name" => "Shorty",
        "password" => "short"
      })

    assert html_response(conn, 200) =~ "password"
    refute Accounts.get_user_by_username("shorty")
  end

  test "admin login page signs in admins only", %{conn: conn} do
    {:ok, admin} =
      Accounts.create_user(%{
        username: "admin#{System.unique_integer([:positive])}",
        display_name: "Admin",
        password: "password123"
      })

    {:ok, admin} = Accounts.promote_admin(admin)

    conn = get(conn, ~p"/admin/login")
    assert html_response(conn, 200) =~ "Admin sign in"

    conn =
      post(conn, ~p"/admin/login", %{
        "username" => admin.username,
        "password" => "password123"
      })

    assert redirected_to(conn) == ~p"/admin"
    assert get_session(conn, :current_user_id) == admin.id

    conn =
      post(build_conn(), ~p"/admin/login", %{
        "username" => "loginuser",
        "password" => "password123"
      })

    assert html_response(conn, 200) =~ "Invalid admin credentials"
  end
end
