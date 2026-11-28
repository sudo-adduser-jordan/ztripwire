defmodule Ztripwire.Repo.Migrations.AddTrackedToCharacters do
  use Ecto.Migration

  def change do
    alter table(:characters) do
      add :tracked, :boolean, null: false, default: true
    end
  end
end
