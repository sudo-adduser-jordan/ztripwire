defmodule Ztripwire.Repo.Migrations.RemoveAngledLinesFromUserSettings do
  use Ecto.Migration

  def up do
    alter table(:user_settings) do
      remove :angled_lines
    end
  end

  def down do
    alter table(:user_settings) do
      add :angled_lines, :boolean, null: false, default: true
    end
  end
end
