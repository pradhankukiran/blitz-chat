defmodule BlitzChatWeb.Plugs.SetCurrentUser do
  import Plug.Conn

  alias BlitzChat.Accounts

  def init(opts), do: opts

  def call(conn, _opts) do
    cond do
      user = current_session_user(conn) ->
        assign(conn, :current_user, user)

      true ->
        guest = Accounts.create_guest_user!()

        conn
        |> put_session(:current_user_id, guest.id)
        |> assign(:current_user, guest)
    end
  end

  defp current_session_user(conn) do
    with user_id when is_binary(user_id) <- get_session(conn, :current_user_id),
         %Accounts.User{} = user <- Accounts.get_user(user_id) do
      user
    else
      _ -> nil
    end
  end
end
