defmodule BlitzChatWeb.Layouts do
  use BlitzChatWeb, :html

  embed_templates "layouts/*"

  attr :flash, :map, required: true
  attr :current_scope, :map, default: nil
  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <main id="main-content" class="min-h-screen bg-gray-50 py-6 sm:py-8" tabindex="-1">
      <.container max_width="xl">
        {render_slot(@inner_block)}
      </.container>
    </main>
    <.flash_group flash={@flash} />
    """
  end

  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id for the toast group"

  def flash_group(assigns) do
    ~H"""
    <.toast_group id={@id} flash={@flash} />
    """
  end
end
