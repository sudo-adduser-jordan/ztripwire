defmodule Ztripwire.Repo.Migrations.DeleteUnconnectedJitaSystems do
  use Ecto.Migration

  @jita_solar_system_id 30_000_142

  @target """
  SELECT ms.id
  FROM map_systems ms
  WHERE ms.solar_system_id = #{@jita_solar_system_id}
    AND ms.unknown = 0
    AND NOT EXISTS (
      SELECT 1
      FROM map_connections c
      WHERE c.from_system_id = ms.id OR c.to_system_id = ms.id
    )
    AND NOT EXISTS (
      SELECT 1 FROM signatures s WHERE s.map_system_id = ms.id
    )
    AND NOT EXISTS (
      SELECT 1
      FROM maps m
      WHERE m.mask_id = ms.mask_id
        AND m.home_solar_system_id = #{@jita_solar_system_id}
    )
  """

  def up do
    execute("UPDATE connection_jumps SET to_system_id = NULL WHERE to_system_id IN (#{@target})")
    execute("DELETE FROM comments WHERE map_system_id IN (#{@target})")
    execute("DELETE FROM flares WHERE map_system_id IN (#{@target})")
    execute("DELETE FROM system_stats WHERE map_system_id IN (#{@target})")
    execute("DELETE FROM map_view_systems WHERE map_system_id IN (#{@target})")
    execute("DELETE FROM map_systems WHERE id IN (#{@target})")
  end

  def down do
    :ok
  end
end
