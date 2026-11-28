defmodule Ztripwire.Repo.Migrations.AddSourceToChainLinks do
  use Ecto.Migration

  def change do
    alter table(:map_connections) do
      add :source, :text, null: false, default: "manual"
    end

    alter table(:signatures) do
      add :source, :text, null: false, default: "manual"
    end
  end
end
