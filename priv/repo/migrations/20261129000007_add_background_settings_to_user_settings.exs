defmodule Ztripwire.Repo.Migrations.AddBackgroundSettingsToUserSettings do
  use Ecto.Migration

  def up do
    alter table(:user_settings) do
      add :background_image, :string
      add :show_background_image, :boolean, null: false, default: true
      add :show_background_video, :boolean, null: false, default: true
    end

    execute "UPDATE user_settings SET background_image = map_background"

    alter table(:user_settings) do
      remove :map_background
    end
  end

  def down do
    alter table(:user_settings) do
      add :map_background, :string
    end

    execute "UPDATE user_settings SET map_background = background_image"

    alter table(:user_settings) do
      remove :background_image
      remove :show_background_image
      remove :show_background_video
    end
  end
end
