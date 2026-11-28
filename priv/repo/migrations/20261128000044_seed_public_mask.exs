defmodule Ztripwire.Repo.Migrations.SeedPublicMask do
  use Ecto.Migration

  def up do
    if Application.get_env(:ztripwire, :seed_public_mask, true) do
      execute("""
      INSERT INTO masks (name, kind, inserted_at, updated_at)
      SELECT 'Public', 'public', CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
      WHERE NOT EXISTS (SELECT 1 FROM masks WHERE kind = 'public')
      """)
    end
  end

  def down do
    :ok
  end
end
