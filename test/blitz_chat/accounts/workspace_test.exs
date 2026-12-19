defmodule BlitzChat.Accounts.WorkspaceTest do
  use BlitzChat.DataCase, async: false

  alias BlitzChat.Accounts

  test "creates a personal workspace and manages members" do
    {:ok, owner} =
      Accounts.create_user(%{
        username: "owner#{System.unique_integer([:positive])}",
        display_name: "Owner",
        password: "password123"
      })

    {:ok, _workspace} = Accounts.ensure_personal_workspace(owner)
    {:ok, workspace} = Accounts.create_workspace("Acme Team", owner.id)

    assert [%{name: "Owner's Workspace", role: "owner"}, %{name: "Acme Team", role: "owner"}] =
             Accounts.list_workspaces(owner.id)

    {:ok, member} =
      Accounts.create_user(%{
        username: "member#{System.unique_integer([:positive])}",
        display_name: "Member",
        password: "password123"
      })

    assert {:ok, _} =
             Accounts.add_workspace_member(workspace.id, member.username, "admin", owner.id)

    assert Accounts.workspace_role(workspace.id, member.id) == "admin"
    assert length(Accounts.list_workspace_members(workspace.id)) == 2
  end
end
