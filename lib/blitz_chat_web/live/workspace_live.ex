defmodule BlitzChatWeb.WorkspaceLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.Accounts

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user
    _ = Accounts.ensure_personal_workspace(user)
    workspaces = Accounts.list_workspaces(user.id)

    {:ok,
     socket
     |> assign(:page_title, "Workspaces")
     |> assign(:workspaces, workspaces)
     |> assign(:members_by_workspace, members_map(workspaces))}
  end

  @impl true
  def handle_event("create_workspace", %{"name" => name}, socket) when is_binary(name) do
    user = socket.assigns.current_user

    case Accounts.create_workspace(name, user.id) do
      {:ok, _workspace} ->
        workspaces = Accounts.list_workspaces(user.id)

        {:noreply,
         socket
         |> assign(:workspaces, workspaces)
         |> assign(:members_by_workspace, members_map(workspaces))
         |> put_flash(:info, "Workspace created")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Could not create workspace")}
    end
  end

  def handle_event("create_workspace", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_event("add_member", %{"workspace_id" => workspace_id} = params, socket) do
    user = socket.assigns.current_user
    username = params |> Map.get("username", "") |> to_string() |> String.trim()
    role = Map.get(params, "role", "member")

    result =
      if String.trim(username) == "" do
        {:error, :user_not_found}
      else
        Accounts.add_workspace_member(workspace_id, username, role, user.id)
      end

    case result do
      {:ok, _member} ->
        workspaces = Accounts.list_workspaces(user.id)

        {:noreply,
         socket
         |> assign(:workspaces, workspaces)
         |> assign(:members_by_workspace, members_map(workspaces))
         |> put_flash(:info, "Member added")}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, "Only workspace owners/admins can add members")}

      {:error, :invalid_role} ->
        {:noreply, put_flash(socket, :error, "Invalid role")}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "User not found or could not be added")}
    end
  end

  def handle_event("add_member", _params, socket), do: {:noreply, socket}

  defp members_map(workspaces) do
    Map.new(workspaces, fn workspace ->
      {workspace.id, Accounts.list_workspace_members(workspace.id)}
    end)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div>
            <.h1 no_margin class="tracking-tight">Workspaces</.h1>
            <.p class="text-sm text-gray-500">
              Organize your account with workspaces and team roles.
            </.p>
          </div>
          <.button link_type="live_redirect" to={~p"/"} variant="ghost" color="gray" size="sm">
            &larr; Back to Lobby
          </.button>
        </div>

        <.card>
          <div class="p-5">
            <.h2 no_margin>Create workspace</.h2>
            <form
              phx-submit="create_workspace"
              id="create-workspace-form"
              class="mt-4 flex flex-wrap items-end gap-3"
            >
              <.field
                name="name"
                id="workspace-name"
                label="Workspace name"
                required
                maxlength="100"
                placeholder="Acme Team"
                wrapper_class="min-w-64 flex-1"
              />
              <.button type="submit" size="sm" phx-disable-with="Creating...">
                Create
              </.button>
            </form>
          </div>
        </.card>

        <.card :for={workspace <- @workspaces}>
          <div class="space-y-4 p-5">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <.h2 no_margin>{workspace.name}</.h2>
              <.badge color="primary" variant="soft" size="sm">{workspace.role}</.badge>
            </div>

            <.table
              id={"workspace-members-#{workspace.id}"}
              rows={@members_by_workspace[workspace.id]}
            >
              <:col :let={member} label="Member">
                <span class="font-medium text-gray-900">{member.display_name}</span>
                <span class="ml-1 text-xs text-gray-400">@{member.username}</span>
              </:col>
              <:col :let={member} label="Role">
                <.badge color="gray" variant="light" size="xs">{member.role}</.badge>
              </:col>
              <:empty_state>
                No members yet
              </:empty_state>
            </.table>

            <form
              :if={workspace.role in ~w(owner admin)}
              phx-submit="add_member"
              id={"add-member-form-#{workspace.id}"}
              class="flex flex-wrap items-end gap-3 border-t border-gray-100 pt-4"
            >
              <input type="hidden" name="workspace_id" value={workspace.id} />
              <.field
                name="username"
                id={"member-username-#{workspace.id}"}
                label="Add member by username"
                required
                placeholder="username"
                wrapper_class="min-w-56 flex-1"
              />
              <.field
                type="select"
                name="role"
                id={"member-role-#{workspace.id}"}
                label="Role"
                options={[{"Member", "member"}, {"Admin", "admin"}, {"Owner", "owner"}]}
              />
              <.button type="submit" size="sm" phx-disable-with="Adding...">
                Add
              </.button>
            </form>
          </div>
        </.card>
      </div>
    </Layouts.app>
    """
  end
end
