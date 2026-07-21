defmodule BlitzChat.Repo.Migrations.AddUsersHashedPassword do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :hashed_password, :string, null: false, default: ""
    end

    # Remove the temporary default after backfill-friendly add.
    # Existing rows (if any) keep "" until re-seeded; new rows must set a real hash.
    execute "ALTER TABLE users ALTER COLUMN hashed_password DROP DEFAULT",
            "ALTER TABLE users ALTER COLUMN hashed_password SET DEFAULT ''"
  end
end
