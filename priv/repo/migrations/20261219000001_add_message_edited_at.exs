defmodule BlitzChat.Repo.Migrations.AddMessageEditedAt do
  use Ecto.Migration

  def change do
    alter table(:messages) do
      add :edited_at, :utc_datetime_usec
    end
  end
end
