defmodule Ztripwire.Demo.Chart do
  alias Ztripwire.Demo.State
  alias Ztripwire.Mapping
  alias Ztripwire.Systems

  @hulls [
    %{type_id: 29_990, name: "Loki"},
    %{type_id: 29_984, name: "Tengu"},
    %{type_id: 33_468, name: "Astero"},
    %{type_id: 33_470, name: "Stratios"},
    %{type_id: 29_986, name: "Legion"},
    %{type_id: 22_456, name: "Sabre"},
    %{type_id: 12_032, name: "Manticore"},
    %{type_id: 42_244, name: "Porpoise"}
  ]

  @info %{
    30_000_142 => %{
      region: "The Forge",
      constellation: "Kimotoro",
      security: 0.9,
      sovereignty: nil
    },
    30_002_187 => %{
      region: "Domain",
      constellation: "Throne Worlds",
      security: 1.0,
      sovereignty: nil
    },
    30_002_659 => %{
      region: "Sinq Laison",
      constellation: "Vieres",
      security: 0.9,
      sovereignty: nil
    },
    30_002_510 => %{
      region: "Heimatar",
      constellation: "Eurgrana",
      security: 0.9,
      sovereignty: nil
    },
    30_002_813 => %{
      region: "The Bleak Lands",
      constellation: "Narai",
      security: 0.2,
      sovereignty: nil
    },
    "1DQ1-A" => %{
      region: "Delve",
      constellation: "1-5GBW",
      security: -1.0,
      sovereignty: %{kind: :alliance, id: 1_354_830_081, name: "Goonswarm Federation"}
    }
  }

  def data(%State{} = state, system, range) do
    labels = labels(range)
    width = bucket_width_hours(range)
    count = length(labels)
    now = DateTime.utc_now()
    since = DateTime.add(now, -count * width * 3600, :second)
    solar_system_id = Map.get(system, :solar_system_id)

    {jumps, ship_kills, pod_kills, npc_kills} =
      cond do
        not Systems.esi_resolvable?(system) ->
          {zeros(count), synthetic(solar_system_id, range, :ship),
           synthetic(solar_system_id, range, :pod), zeros(count)}

        true ->
          rows =
            state.activities
            |> Enum.filter(
              &(&1.solar_system_id == solar_system_id and at_or_after?(&1.recorded_at, since))
            )

          if rows == [] do
            {synthetic(solar_system_id, range, :jumps), synthetic(solar_system_id, range, :ship),
             synthetic(solar_system_id, range, :pod), synthetic(solar_system_id, range, :npc)}
          else
            Mapping.bucket_activity(rows, now, count, width)
          end
      end

    %{
      labels: labels,
      jumps: jumps,
      ship_kills: ship_kills,
      pod_kills: pod_kills,
      npc_kills: npc_kills
    }
  end

  def kills(system) do
    solar_system_id = Map.get(system, :solar_system_id) || 30_000_142
    now = DateTime.utc_now()

    Enum.map(0..4, fn index ->
      hull = Enum.at(@hulls, :erlang.phash2({solar_system_id, index}, length(@hulls)))
      seed = :erlang.phash2({solar_system_id, index, :kill}, 1_000)

      %{
        id: 800_000_000 + :erlang.phash2({solar_system_id, index}, 199_999_999),
        time: DateTime.add(now, -(index * 41 + 9) * 60, :second),
        ship_type_id: hull.type_id,
        ship_name: hull.name,
        value: (seed + 1) * 1_000_000,
        npc: false,
        solo: index == 0,
        url: "https://zkillboard.com/system/#{solar_system_id}/"
      }
    end)
  end

  def info(system) do
    solar_system_id = Map.get(system, :solar_system_id)
    name = Map.get(system, :name)

    cond do
      not is_integer(solar_system_id) ->
        {:error, :wormhole}

      solar_system_id >= 31_000_000 ->
        {:error, :wormhole}

      info = Map.get(@info, solar_system_id) ->
        {:ok, info}

      info = Map.get(@info, name) ->
        {:ok, info}

      true ->
        {:ok,
         %{
           region: "New Eden",
           constellation: "Uncharted",
           security: Map.get(system, :security),
           sovereignty: nil
         }}
    end
  end

  defp labels("48h"), do: ["48h", "42h", "36h", "30h", "24h", "18h", "12h", "6h", "0h"]
  defp labels("week"), do: ["7d", "6d", "5d", "4d", "3d", "2d", "1d", "0d"]
  defp labels(_), do: ["24h", "21h", "18h", "15h", "12h", "9h", "6h", "3h", "0h"]

  defp bucket_width_hours("48h"), do: 6
  defp bucket_width_hours("week"), do: 24
  defp bucket_width_hours(_), do: 3

  defp zeros(count), do: List.duplicate(0, count)

  defp synthetic(solar_system_id, range, kind) do
    range
    |> labels()
    |> Enum.with_index()
    |> Enum.map(fn {_label, index} ->
      seed = :erlang.phash2({solar_system_id, range, kind, index}, 1_000)

      case kind do
        :jumps -> 20 + rem(seed, 90)
        :ship -> rem(seed, 7)
        :pod -> rem(seed, 3)
        :npc -> rem(seed, 60)
      end
    end)
  end

  defp at_or_after?(%DateTime{} = time, since), do: DateTime.compare(time, since) != :lt

  defp at_or_after?(%NaiveDateTime{} = time, since),
    do: NaiveDateTime.compare(time, DateTime.to_naive(since)) != :lt
end
