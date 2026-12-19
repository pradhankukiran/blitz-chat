defmodule BlitzChat.Repo.Migrations.AddMessageSearchIndex do
  use Ecto.Migration

  def change do
    execute(
      "CREATE INDEX messages_body_search_idx ON messages USING GIN (to_tsvector('english', body))",
      "DROP INDEX messages_body_search_idx"
    )
  end
end
