defmodule Ztripwire.Repo.Migrations.BackfillGateSignatures do
  use Ecto.Migration

  def up do
    execute("""
    INSERT OR IGNORE INTO signatures
      (map_system_id, sig_id, kind, site_type, type_name, life_length, expires_at,
       source, inserted_at, updated_at)
    SELECT
      c.from_system_id,
      'GATE-' || c.id,
      'signature',
      'gate',
      to_system.name,
      NULL,
      NULL,
      'manual',
      strftime('%Y-%m-%dT%H:%M:%SZ', 'now'),
      strftime('%Y-%m-%dT%H:%M:%SZ', 'now')
    FROM map_connections c
    JOIN map_systems from_system ON from_system.id = c.from_system_id
    JOIN map_systems to_system ON to_system.id = c.to_system_id
    WHERE c.hole_type = 'GATE'
      AND NOT EXISTS (
        SELECT 1
        FROM signatures s
        WHERE s.map_system_id = c.from_system_id
          AND s.site_type = 'gate'
          AND lower(s.type_name) = lower(to_system.name)
      )
    """)
  end

  def down do
    :ok
  end
end
