defmodule Ztripwire.Repo.Migrations.AddFavoriteSystemsToUserSettings do
  use Ecto.Migration

  def change do
    alter table(:user_settings) do
      add :favorite_systems, {:array, :integer}
    end
  end
end
