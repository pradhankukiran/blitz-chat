defmodule BlitzChatWeb.ApiKeysLive do
  use BlitzChatWeb, :live_view

  alias BlitzChat.ApiKeys

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    {:ok,
     socket
     |> assign(:page_title, "API Keys")
     |> assign(:raw_key, nil)
     |> assign(:keys, ApiKeys.list_keys(user_id: user.id))}
  end

  @impl true
  def handle_event("create_key", params, socket) do
    label = params |> Map.get("label", "") |> to_string() |> String.trim()

    scopes =
      params |> Map.get("scopes", []) |> List.wrap() |> Enum.filter(&(&1 in ~w(read write)))

    cond do
      label == "" ->
        {:noreply, put_flash(socket, :error, "Key label is required")}

      scopes == [] ->
        {:noreply, put_flash(socket, :error, "Select at least one scope")}

      true ->
        user = socket.assigns.current_user

        case ApiKeys.create_key(%{label: label, scopes: scopes}, user.id) do
          {:ok, _key, raw_key} ->
            {:noreply,
             socket
             |> assign(:raw_key, raw_key)
             |> assign(:keys, ApiKeys.list_keys(user_id: user.id))
             |> put_flash(:info, "API key created")}

          {:error, _changeset} ->
            {:noreply, put_flash(socket, :error, "Could not create API key")}
        end
    end
  end

  @impl true
  def handle_event("revoke_key", %{"id" => id}, socket) do
    if Enum.any?(socket.assigns.keys, &(&1.id == id)) do
      case ApiKeys.revoke_key(id) do
        {:ok, _key} ->
          {:noreply,
           socket
           |> assign(:keys, ApiKeys.list_keys(user_id: socket.assigns.current_user.id))
           |> put_flash(:info, "API key revoked")}

        {:error, _} ->
          {:noreply, put_flash(socket, :error, "Could not revoke API key")}
      end
    else
      {:noreply, put_flash(socket, :error, "API key not found")}
    end
  end

  def handle_event("dismiss_raw_key", _params, socket) do
    {:noreply, assign(socket, :raw_key, nil)}
  end

  defp format_datetime(nil), do: "Never"

  defp format_datetime(%DateTime{} = datetime) do
    Calendar.strftime(datetime, "%Y-%m-%d %H:%M UTC")
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <div class="space-y-6">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div>
            <.h1 no_margin class="tracking-tight">API Keys</.h1>
            <.p class="text-sm text-gray-500">
              Create keys for the versioned REST API. Keys are shown once after creation.
            </.p>
          </div>
          <.button
            link_type="live_redirect"
            to={~p"/"}
            variant="ghost"
            color="gray"
            size="sm"
          >
            &larr; Back to Lobby
          </.button>
        </div>

        <.alert
          :if={@raw_key}
          id="new-api-key-panel"
          color="success"
          variant="outline"
          heading="Copy your new API key now"
          with_icon
        >
          It won't be shown again.
          <code
            id="new-api-key-value"
            class="mt-2 block break-all rounded-lg bg-gray-100 p-3 font-mono text-sm text-gray-900"
          >
            {@raw_key}
          </code>
          <:actions>
            <.button
              type="button"
              variant="ghost"
              color="gray"
              size="xs"
              phx-click="dismiss_raw_key"
            >
              Dismiss
            </.button>
          </:actions>
        </.alert>

        <.card>
          <div class="p-5">
            <.h2 no_margin>Create key</.h2>
            <form phx-submit="create_key" id="create-api-key-form" class="mt-4 space-y-4">
              <.field
                name="label"
                id="key-label"
                label="Label"
                required
                maxlength="100"
                placeholder="My integration"
                wrapper_class="max-w-md"
              />
              <.field
                type="checkbox-group"
                name="scopes"
                label="Scopes"
                options={[{"Read", "read"}, {"Write", "write"}]}
                checked={["read"]}
                group_layout="row"
              />
              <.button type="submit" size="sm" phx-disable-with="Creating...">
                Create API key
              </.button>
            </form>
          </div>
        </.card>

        <.card>
          <div class="border-b border-gray-200 p-5">
            <.h2 no_margin>Your keys</.h2>
          </div>
          <.table id="api-keys-table" rows={@keys}>
            <:col :let={key} label="Label">
              <span class="font-medium text-gray-900">{key.label}</span>
            </:col>
            <:col :let={key} label="Prefix">
              <span class="font-mono text-xs text-gray-600">{key.key_prefix}…</span>
            </:col>
            <:col :let={key} label="Scopes">
              <div class="flex flex-wrap gap-1">
                <.badge :for={scope <- key.scopes} color="gray" variant="light" size="xs">
                  {scope}
                </.badge>
              </div>
            </:col>
            <:col :let={key} label="Status">
              <.badge
                color={if key.is_active, do: "success", else: "gray"}
                variant="soft"
                size="sm"
              >
                {if key.is_active, do: "Active", else: "Revoked"}
              </.badge>
            </:col>
            <:col :let={key} label="Last used">
              <span class="text-gray-500">{format_datetime(key.last_used_at)}</span>
            </:col>
            <:col :let={key} label="Created">
              <span class="text-gray-500">{format_datetime(key.inserted_at)}</span>
            </:col>
            <:col :let={key} label="">
              <.button
                :if={key.is_active}
                type="button"
                variant="ghost"
                color="danger"
                size="xs"
                phx-click="revoke_key"
                phx-value-id={key.id}
                data-confirm="Revoke this API key?"
              >
                Revoke
              </.button>
            </:col>
            <:empty_state>
              <.empty
                variant="compact"
                size="sm"
                title="No API keys yet"
                description="Create a key to start using the REST API."
              />
            </:empty_state>
          </.table>
        </.card>
      </div>
    </Layouts.app>
    """
  end
end
