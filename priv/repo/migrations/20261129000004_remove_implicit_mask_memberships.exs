defmodule Ztripwire.Repo.Migrations.RemoveImplicitMaskMemberships do
  use Ecto.Migration

  def up do
    execute("""
    DELETE FROM mask_memberships
    WHERE EXISTS (
      SELECT 1
      FROM masks m
      JOIN characters c ON c.id = mask_memberships.character_id
      WHERE m.id = mask_memberships.mask_id
        AND (
          (
            m.kind = 'corporation' AND
            c.corporation_id IS NOT NULL AND
            (
              c.corporation_id = m.eve_owner_id OR
              EXISTS (
                SELECT 1
                FROM mask_corporations mc
                WHERE mc.mask_id = m.id AND mc.corporation_id = c.corporation_id
              )
            )
          ) OR (
            m.kind = 'alliance' AND
            c.alliance_id IS NOT NULL AND
            c.alliance_id = m.eve_owner_id
          )
        )
    )
    """)
  end

  def down do
    :ok
  end
end
