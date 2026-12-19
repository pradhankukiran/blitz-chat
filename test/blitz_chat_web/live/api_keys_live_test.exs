defmodule BlitzChatWeb.ApiKeysLiveTest do
  use BlitzChatWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  alias BlitzChat.{Accounts, ApiKeys}

  defp user_fixture do
    {:ok, user} =
      Accounts.create_user(%{
        username: "u#{System.unique_integer([:positive])}",
        display_name: "API User",
        password: "password123"
      })

    user
  end

  test "creates and revokes API keys", %{conn: conn} do
    user = user_fixture()
    conn = Plug.Test.init_test_session(conn, current_user_id: user.id)

    {:ok, view, _html} = live(conn, "/settings/api-keys")

    view
    |> form("#create-api-key-form", %{"label" => "integration", "scopes" => ["read"]})
    |> render_submit()

    assert has_element?(view, "#new-api-key-panel")
    html = view |> element("#new-api-key-value") |> render()
    [raw_key] = Regex.run(~r/>\s*([^<\s]+)\s*<\/code>/, html, capture: :all_but_first)
    assert {:ok, _key} = ApiKeys.verify_key(raw_key)

    key = hd(ApiKeys.list_keys(user_id: user.id))
    assert key.label == "integration"
    assert key.scopes == ["read"]

    view |> element("button[phx-click='revoke_key'][phx-value-id='#{key.id}']") |> render_click()
    assert ApiKeys.verify_key(raw_key) == :error
  end
end
