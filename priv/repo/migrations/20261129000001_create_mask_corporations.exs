defmodule Ztripwire.Repo.Migrations.CreateMaskCorporations do
  use Ecto.Migration

  def up do
    create table(:mask_corporations) do
      add :mask_id, references(:masks, on_delete: :delete_all), null: false
      add :corporation_id, :integer, null: false
      add :name, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:mask_corporations, [:mask_id, :corporation_id])
    create index(:mask_corporations, [:corporation_id])

    flush()

    execute("""
    INSERT INTO mask_corporations (mask_id, corporation_id, name, inserted_at, updated_at)
    SELECT id, eve_owner_id, name, inserted_at, updated_at
    FROM masks
    WHERE kind = 'corporation' AND eve_owner_id IS NOT NULL
    """)
  end

  def down do
    drop table(:mask_corporations)
  end
end
