defmodule Ztripwire.Repo.Migrations.AddChartViewToUserSettings do
  use Ecto.Migration

  def up do
    alter table(:user_settings) do
      add :chart_view, :text, null: false, default: "graph"
    end
  end

  def down do
    alter table(:user_settings) do
      remove :chart_view
    end
  end
end
