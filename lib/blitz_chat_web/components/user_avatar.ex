defmodule BlitzChatWeb.UserAvatar do
  @moduledoc false
  use Phoenix.Component

  @palette [
    "bg-rose-500 text-white",
    "bg-orange-500 text-white",
    "bg-amber-500 text-white",
    "bg-emerald-500 text-white",
    "bg-cyan-500 text-white",
    "bg-blue-500 text-white",
    "bg-indigo-500 text-white",
    "bg-violet-500 text-white",
    "bg-fuchsia-500 text-white",
    "bg-pink-500 text-white"
  ]

  attr :user, :map, required: true
  attr :size, :string, default: "size-8 text-xs"

  def avatar(assigns) do
    key = Map.get(assigns.user, :id) || Map.get(assigns.user, :display_name) || "?"

    assigns =
      assign(assigns,
        initials: initials(assigns.user),
        color: Enum.at(@palette, :erlang.phash2(key, length(@palette)))
      )

    ~H"""
    <span
      class={[
        "inline-flex shrink-0 items-center justify-center rounded-full font-semibold select-none",
        @size,
        @color
      ]}
      aria-hidden="true"
    >
      {@initials}
    </span>
    """
  end

  defp initials(user) do
    name =
      to_string(Map.get(user, :display_name) || Map.get(user, :username) || "?")

    initials =
      name
      |> String.split(~r/\s+/, trim: true)
      |> Enum.take(2)
      |> Enum.map_join("", &String.first/1)
      |> String.upcase()

    if initials == "", do: "?", else: initials
  end
end
