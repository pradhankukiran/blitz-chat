defmodule BlitzChat.Chat.Attachment do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "attachments" do
    field :filename, :string
    field :content_type, :string
    field :size, :integer
    field :url, :string

    belongs_to :message, BlitzChat.Chat.Message

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  def changeset(attachment, attrs) do
    attachment
    |> cast(attrs, [:filename, :content_type, :size, :url])
    |> validate_required([:filename, :content_type, :size, :url])
    |> validate_number(:size, greater_than_or_equal_to: 0)
  end
end
