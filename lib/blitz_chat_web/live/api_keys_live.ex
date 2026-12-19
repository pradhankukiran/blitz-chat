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
            <h1 class="text-2xl font-bold tracking-tight text-gray-900">API Keys</h1>
            <p class="text-sm text-gray-500">
              Create keys for the versioned REST API. Keys are shown once after creation.
            </p>
          </div>
          <.link navigate={~p"/"} class="btn btn-ghost btn-sm">&larr; Back to Lobby</.link>
        </div>

        <div
          :if={@raw_key}
          id="new-api-key-panel"
          class="rounded-xl border border-emerald-200 bg-emerald-50 p-4"
        >
          <div class="flex items-start justify-between gap-3">
            <div class="min-w-0">
              <p class="text-sm font-semibold text-emerald-900">
                Copy your new API key now. It won't be shown again.
              </p>
              <code
                id="new-api-key-value"
                class="mt-2 block break-all rounded-lg bg-white p-3 text-sm text-gray-900"
              >
                {@raw_key}
              </code>
            </div>
            <button
              type="button"
              class="btn btn-ghost btn-xs"
              phx-click="dismiss_raw_key"
            >
              Dismiss
            </button>
          </div>
        </div>

        <section class="rounded-xl border border-gray-200 bg-white p-5">
          <h2 class="text-lg font-semibold text-gray-900">Create key</h2>
          <form phx-submit="create_key" id="create-api-key-form" class="mt-4 space-y-4">
            <div>
              <label class="mb-1 block text-sm font-medium text-gray-700" for="key-label">
                Label
              </label>
              <input
                id="key-label"
                type="text"
                name="label"
                required
                maxlength="100"
                class="input input-bordered w-full max-w-md"
                placeholder="My integration"
              />
            </div>
            <fieldset>
              <legend class="mb-2 text-sm font-medium text-gray-700">Scopes</legend>
              <div class="flex flex-wrap gap-4 text-sm text-gray-700">
                <label class="flex items-center gap-2">
                  <input
                    type="checkbox"
                    name="scopes[]"
                    value="read"
                    checked
                    class="checkbox checkbox-sm"
                  /> Read
                </label>
                <label class="flex items-center gap-2">
                  <input
                    type="checkbox"
                    name="scopes[]"
                    value="write"
                    class="checkbox checkbox-sm"
                  /> Write
                </label>
              </div>
            </fieldset>
            <button type="submit" class="btn btn-neutral btn-sm" phx-disable-with="Creating...">
              Create API key
            </button>
          </form>
        </section>

        <section class="rounded-xl border border-gray-200 bg-white">
          <div class="border-b border-gray-200 px-5 py-4">
            <h2 class="text-lg font-semibold text-gray-900">Your keys</h2>
          </div>
          <p :if={@keys == []} class="px-5 py-10 text-center text-sm text-gray-400">
            No API keys yet.
          </p>
          <div :if={@keys != []} class="overflow-x-auto">
            <table class="w-full text-sm">
              <thead>
                <tr class="border-b border-gray-100 text-left text-xs uppercase tracking-wide text-gray-400">
                  <th class="px-5 py-3 font-medium">Label</th>
                  <th class="px-5 py-3 font-medium">Prefix</th>
                  <th class="px-5 py-3 font-medium">Scopes</th>
                  <th class="px-5 py-3 font-medium">Status</th>
                  <th class="px-5 py-3 font-medium">Last used</th>
                  <th class="px-5 py-3 font-medium">Created</th>
                  <th class="px-5 py-3 font-medium"></th>
                </tr>
              </thead>
              <tbody>
                <tr :for={key <- @keys} class="border-b border-gray-50 last:border-0">
                  <td class="px-5 py-3 font-medium text-gray-900">{key.label}</td>
                  <td class="px-5 py-3 font-mono text-xs text-gray-600">
                    {key.key_prefix}…
                  </td>
                  <td class="px-5 py-3">
                    <div class="flex flex-wrap gap-1">
                      <span :for={scope <- key.scopes} class="badge badge-ghost badge-xs">
                        {scope}
                      </span>
                    </div>
                  </td>
                  <td class="px-5 py-3">
                    <span class={[
                      "badge badge-sm",
                      key.is_active && "badge-success",
                      !key.is_active && "badge-ghost"
                    ]}>
                      {if key.is_active, do: "Active", else: "Revoked"}
                    </span>
                  </td>
                  <td class="px-5 py-3 text-gray-500">{format_datetime(key.last_used_at)}</td>
                  <td class="px-5 py-3 text-gray-500">{format_datetime(key.inserted_at)}</td>
                  <td class="px-5 py-3 text-right">
                    <button
                      :if={key.is_active}
                      type="button"
                      class="btn btn-ghost btn-xs text-red-600"
                      phx-click="revoke_key"
                      phx-value-id={key.id}
                      data-confirm="Revoke this API key?"
                    >
                      Revoke
                    </button>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
