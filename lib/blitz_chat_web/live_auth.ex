defmodule BlitzChatWeb.LiveAuth do
  import Phoenix.LiveView
  import Phoenix.Component

  alias BlitzChat.Accounts

  def on_mount(:default, _params, session, socket) do
    user =
      case session["current_user_id"] do
        user_id when is_binary(user_id) -> Accounts.get_user(user_id)
        _ -> nil
      end

    user = user || Accounts.create_guest_user!()
    {:cont, assign(socket, :current_user, user)}
  end

  def on_mount(:ensure_admin, _params, _session, socket) do
    case socket.assigns[:current_user] do
      %{admin: true} ->
        {:cont, socket}

      _ ->
        {:halt,
         socket
         |> put_flash(:error, "Admin access required")
         |> redirect(to: "/")}
    end
  end
end
