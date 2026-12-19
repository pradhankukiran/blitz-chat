defmodule BlitzChat.Chat.Room do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "rooms" do
    field :name, :string
    field :slug, :string
    field :description, :string
    field :max_members, :integer, default: 100
    field :is_archived, :boolean, default: false

    belongs_to :creator, BlitzChat.Accounts.User, foreign_key: :created_by

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(room, attrs) do
    room
    |> cast(attrs, [:name, :description, :max_members])
    |> validate_required([:name])
    |> validate_length(:name, max: 100)
    |> validate_length(:description, max: 2000)
    |> validate_number(:max_members, greater_than: 0, less_than_or_equal_to: 10_000)
    |> generate_slug()
    |> unique_constraint(:slug)
    |> foreign_key_constraint(:created_by)
  end

  defp generate_slug(changeset) do
    case get_change(changeset, :name) do
      nil ->
        changeset

      name ->
        case Slug.slugify(name) do
          slug when is_binary(slug) and slug != "" ->
            changeset
            |> put_change(:slug, slug)
            |> validate_length(:slug, max: 255)

          _ ->
            add_error(changeset, :name, "must contain letters or numbers")
        end
    end
  end
end
