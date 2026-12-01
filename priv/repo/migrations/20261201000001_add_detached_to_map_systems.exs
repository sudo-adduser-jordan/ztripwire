defmodule Ztripwire.Repo.Migrations.AddDetachedToMapSystems do
  use Ecto.Migration

  def change do
    alter table(:map_systems) do
      add :detached, :boolean, default: false, null: false
    end
  end
end
