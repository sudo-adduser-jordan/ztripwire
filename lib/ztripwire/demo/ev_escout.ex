defmodule Ztripwire.Demo.EVEScout do
  alias Ztripwire.Demo
  alias Ztripwire.Demo.State
  alias Ztripwire.EVEScout, as: Upstream
  alias Ztripwire.Mapping.Map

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

  def import(%State{} = state, %Map{} = map, character) do
    state = clear_links(state, map.mask_id)
    existing_systems = Demo.list_systems(state, map.mask_id)

    case ensure_system(state, map, @thera_solar_system_id, @thera_name) do
      {nil, state} ->
        {{:ok, %{thera: nil, imported: 0}}, state}

      {thera, state} ->
        {imported, state} =
          entries()
          |> Upstream.thera_links()
          |> Enum.reduce({0, state}, fn entry, {count, state} ->
            {linked, state} = import_link(state, map, thera, entry, character)
            if linked, do: {count + 1, state}, else: {count, state}
          end)

        state = anchor(state, map, thera, existing_systems)
        {{:ok, %{thera: thera, imported: imported}}, state}
    end
  end

  def clear_links(%State{} = state, mask_id) do
    system_ids =
      state.systems
      |> Enum.filter(&(&1.mask_id == mask_id))
      |> Enum.map(& &1.id)
      |> MapSet.new()

    connections =
      Enum.reject(state.connections, &(&1.mask_id == mask_id and &1.source == "eve-scout"))

    signatures =
      Enum.reject(
        state.signatures,
        &(&1.source == "eve-scout" and MapSet.member?(system_ids, &1.map_system_id))
      )

    %{state | connections: connections, signatures: signatures}
  end

  defp import_link(state, map, thera, entry, character) do
    {far_id, far_name, thera_sig, far_sig} = sides(entry)

    if is_integer(far_id) and far_id != thera.solar_system_id and is_binary(far_name) do
      {far, state} = ensure_system(state, map, far_id, far_name)

      if is_nil(far) do
        {false, state}
      else
        if Demo.connection_between(state, map.mask_id, thera.id, far.id) == nil do
          {{:ok, _connection, _created?}, state} =
            Demo.upsert_connection(state, map.mask_id, thera.id, far.id, %{
              hole_type: entry["wh_type"],
              time_status: time_status(entry["remaining_hours"]),
              mass_status: "stable",
              source: "eve-scout"
            })

          state = ensure_signature(state, thera, thera_sig, entry, character)
          state = ensure_signature(state, far, far_sig, entry, character)
          {true, state}
        else
          {false, state}
        end
      end
    else
      {false, state}
    end
  end

  defp ensure_system(state, map, solar_system_id, name) do
    attrs = %{solar_system_id: solar_system_id, name: name}

    case Demo.ensure_chain_system(state, map, attrs) do
      {{:ok, system, _created?}, state} -> {system, state}
      {_error, state} -> {nil, state}
    end
  end

  defp ensure_signature(state, system, sig_id, entry, character) do
    if Enum.any?(Demo.list_signatures(state, system.id), &(&1.sig_id == sig_id)) do
      state
    else
      attrs = %{
        sig_id: sig_id,
        kind: "signature",
        site_type: "wormhole",
        type_name: "EVE-Scout Wormhole (#{entry["wh_type"] || "????"})",
        life_length: life_length(entry["remaining_hours"]),
        expires_at: parse_time(entry["expires_at"]),
        inserted_at: parse_time(entry["created_at"]),
        source: "eve-scout"
      }

      case Demo.create_signature(state, system, attrs, character) do
        {{:ok, _signature}, state} -> state
        {_error, state} -> state
      end
    end
  end

  defp anchor(state, map, thera, existing_systems) do
    anchor =
      Enum.find(
        existing_systems,
        &(&1.id != thera.id and &1.solar_system_id == map.home_solar_system_id)
      )

    if anchor && Demo.connection_between(state, map.mask_id, thera.id, anchor.id) == nil do
      case Demo.upsert_connection(state, map.mask_id, thera.id, anchor.id, %{
             source: "eve-scout"
           }) do
        {{:ok, _connection, _created?}, state} -> state
        {_error, state} -> state
      end
    else
      state
    end
  end

  defp sides(entry) do
    if entry["out_system_id"] == @thera_solar_system_id do
      {entry["in_system_id"], entry["in_system_name"], entry["out_signature"],
       entry["in_signature"]}
    else
      {entry["out_system_id"], entry["out_system_name"], entry["in_signature"],
       entry["out_signature"]}
    end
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

  defp life_length(hours) when is_number(hours) and hours > 0, do: round(hours * 3600)
  defp life_length(_), do: 1

  defp time_status(hours) when is_number(hours) and hours < 1, do: "<1h"
  defp time_status(hours) when is_number(hours) and hours < 4, do: "critical"
  defp time_status(_), do: "stable"

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, time, _offset} -> DateTime.to_naive(time)
      _ -> nil
    end
  end

  defp parse_time(_), do: nil
end
