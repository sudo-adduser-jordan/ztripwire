defmodule Ztripwire.Repo.Migrations.AddShowFavoritesToUserSettings do
  use Ecto.Migration

  def up do
    alter table(:user_settings) do
      add :show_favorites, :boolean, null: false, default: false
    end
  end

  def down do
    alter table(:user_settings) do
      remove :show_favorites
    end
  end
end
