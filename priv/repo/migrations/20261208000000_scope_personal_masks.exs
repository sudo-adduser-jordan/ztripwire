defmodule Ztripwire.Repo.Migrations.ScopePersonalMasks do
  use Ecto.Migration

  def up do
    alter table(:masks) do
      add :owner_user_id, references(:users, on_delete: :nilify_all)
    end

    create index(:masks, [:owner_user_id])
    create unique_index(:masks, [:kind, :owner_user_id])

    flush()

    execute("""
    UPDATE masks
    SET owner_user_id = (
      SELECT characters.user_id
      FROM mask_memberships
      INNER JOIN characters ON characters.id = mask_memberships.character_id
      WHERE mask_memberships.mask_id = masks.id AND characters.user_id IS NOT NULL
      ORDER BY mask_memberships.character_id
      LIMIT 1
    )
    WHERE kind = 'personal' AND owner_user_id IS NULL
    """)

    execute("""
    UPDATE comments
    SET mask_id = (
      SELECT map_systems.mask_id
      FROM map_systems
      WHERE map_systems.id = comments.map_system_id
    )
    WHERE mask_id IS NULL
    """)
  end

  def down do
    drop index(:masks, [:owner_user_id])
    drop index(:masks, [:kind, :owner_user_id])

    alter table(:masks) do
      remove :owner_user_id
    end
  end
end
