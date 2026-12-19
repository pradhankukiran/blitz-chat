defmodule BlitzChat.Chat.Message do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "messages" do
    field :body, :string
    field :edited_at, :utc_datetime_usec

    belongs_to :room, BlitzChat.Chat.Room
    belongs_to :user, BlitzChat.Accounts.User
    has_many :attachments, BlitzChat.Chat.Attachment

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  def changeset(message, attrs) do
    message
    |> cast(attrs, [:body])
    |> validate_required([:body])
    |> validate_length(:body, min: 1, max: 5000)
    |> foreign_key_constraint(:room_id)
    |> foreign_key_constraint(:user_id)
  end

  def update_changeset(message, attrs) do
    message
    |> changeset(attrs)
    |> put_change(:edited_at, DateTime.utc_now())
  end
end
