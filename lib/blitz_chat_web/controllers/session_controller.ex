defmodule BlitzChatWeb.SessionController do
  use BlitzChatWeb, :controller

  plug BlitzChatWeb.Plugs.RateLimit,
       [bucket: "login", limit: 10, window_ms: 60_000]
       when action in [:create, :create_register, :create_admin]

  def new(conn, _params) do
    if conn.assigns[:current_user] do
      redirect(conn, to: ~p"/")
    else
      render(conn, :new, action: ~p"/login")
    end
  end

  def new_admin(conn, _params) do
    if match?(%{admin: true}, conn.assigns[:current_user]) do
      redirect(conn, to: ~p"/admin")
    else
      render(conn, :new,
        action: ~p"/admin/login",
        subtitle: "Sign in with an admin account",
        page_title: "Admin sign in"
      )
    end
  end

  def create(conn, %{"username" => username, "password" => password}) do
    case BlitzChat.Accounts.authenticate_user(username, password) do
      {:ok, user} ->
        conn
        |> renew_session()
        |> put_session(:current_user_id, user.id)
        |> redirect(to: ~p"/")

      :error ->
        conn
        |> put_flash(:error, "Invalid username or password")
        |> render(:new, action: ~p"/login")
    end
  end

  def create(conn, _params) do
    conn
    |> put_flash(:error, "Username and password are required")
    |> render(:new, action: ~p"/login")
  end

  def create_admin(conn, %{"username" => username, "password" => password}) do
    case BlitzChat.Accounts.authenticate_user(username, password) do
      {:ok, %{admin: true} = user} ->
        conn
        |> renew_session()
        |> put_session(:current_user_id, user.id)
        |> redirect(to: ~p"/admin")

      _ ->
        conn
        |> put_flash(:error, "Invalid admin credentials")
        |> render(:new,
          action: ~p"/admin/login",
          subtitle: "Sign in with an admin account",
          page_title: "Admin sign in"
        )
    end
  end

  def create_admin(conn, _params) do
    conn
    |> put_flash(:error, "Username and password are required")
    |> render(:new,
      action: ~p"/admin/login",
      subtitle: "Sign in with an admin account",
      page_title: "Admin sign in"
    )
  end

  def new_register(conn, _params) do
    if conn.assigns[:current_user] do
      redirect(conn, to: ~p"/")
    else
      render(conn, :register)
    end
  end

  def create_register(conn, params) do
    attrs = %{
      username: params["username"],
      display_name: params["display_name"],
      password: params["password"]
    }

    case BlitzChat.Accounts.register_user(attrs) do
      {:ok, user} ->
        conn
        |> renew_session()
        |> put_session(:current_user_id, user.id)
        |> redirect(to: ~p"/")

      {:error, changeset} ->
        conn
        |> put_flash(:error, format_errors(changeset))
        |> render(:register)
    end
  end

  def delete(conn, _params) do
    conn
    |> renew_session()
    |> redirect(to: ~p"/")
  end

  defp renew_session(conn) do
    conn
    |> configure_session(renew: true)
    |> clear_session()
  end

  defp format_errors(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Enum.reduce(opts, msg, fn {key, value}, acc ->
        String.replace(acc, "%{#{key}}", to_string(value))
      end)
    end)
    |> Enum.map(fn {field, errors} -> "#{field}: #{Enum.join(errors, ", ")}" end)
    |> Enum.join("; ")
  end
end
