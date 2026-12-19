defmodule BlitzChat.Repo.Migrations.CreateAttachments do
  use Ecto.Migration

  def change do
    create table(:attachments, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :message_id, references(:messages, type: :binary_id, on_delete: :delete_all),
        null: false

      add :filename, :string, null: false
      add :content_type, :string, null: false
      add :size, :integer, null: false
      add :url, :string, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:attachments, [:message_id])
  end
end
