defmodule Ztripwire.Repo.Migrations.CreateBranding do
  use Ecto.Migration

  def up do
    create table(:branding) do
      add :corporation_id, :integer
      add :name, :text

      timestamps(type: :utc_datetime)
    end
  end

  def down do
    drop table(:branding)
  end
end
