defmodule Ztripwire.Demo.EVEScout do
  @thera_solar_system_id 31_000_005
  @thera_name "Thera"

  def entries do
    now = DateTime.utc_now()

    [
      entry("Jita", 30_000_142, "R943", 18.0, "JIT-901", "THR-901", now, 2),
      entry("Amarr", 30_002_187, "U210", 3.5, "AMA-901", "THR-902", now, 5),
      entry("Tama", 30_002_813, "N770", 0.5, "TAM-901", "THR-903", now, 1),
      entry("Dodixie", 30_002_659, "Y790", 40.0, "DOD-901", "THR-904", now, 8)
    ]
  end

  defp entry(
         name,
         solar_system_id,
         wh_type,
         remaining_hours,
         in_signature,
         out_signature,
         now,
         hours
       ) do
    created_at = DateTime.add(now, -hours * 3600, :second)
    expires_at = DateTime.add(created_at, round(remaining_hours * 3600), :second)

    %{
      "in_system_id" => solar_system_id,
      "in_system_name" => name,
      "out_system_id" => @thera_solar_system_id,
      "out_system_name" => @thera_name,
      "in_signature" => in_signature,
      "out_signature" => out_signature,
      "wh_type" => wh_type,
      "remaining_hours" => remaining_hours,
      "created_at" => DateTime.to_iso8601(created_at),
      "expires_at" => DateTime.to_iso8601(expires_at)
    }
  end
end
