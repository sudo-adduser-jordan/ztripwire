defmodule Ztripwire.Sde.Sync do
  import Ecto.Query, only: [from: 2]

  alias Ztripwire.Log
  alias Ztripwire.Repo
  alias Ztripwire.Sde.{Constellation, Faction, Gate, Region, Station, Type, Version}
  alias Ztripwire.Sde.System, as: SdeSystem

  @default_sde Path.expand("../../../priv/sde/eve-online-static-data-latest-jsonl.zip", __DIR__)

  @files [
    "_sde.jsonl",
    "mapRegions.jsonl",
    "mapConstellations.jsonl",
    "mapSolarSystems.jsonl",
    "mapStars.jsonl",
    "mapSecondarySuns.jsonl",
    "mapStargates.jsonl",
    "npcStations.jsonl",
    "npcCorporations.jsonl",
    "stationOperations.jsonl",
    "stationServices.jsonl",
    "types.jsonl",
    "groups.jsonl",
    "categories.jsonl",
    "mapPlanets.jsonl",
    "mapMoons.jsonl",
    "mapAsteroidBelts.jsonl",
    "factions.jsonl"
  ]

  @required [
    "_sde.jsonl",
    "mapRegions.jsonl",
    "mapConstellations.jsonl",
    "mapSolarSystems.jsonl",
    "mapStars.jsonl",
    "mapSecondarySuns.jsonl",
    "mapStargates.jsonl",
    "npcStations.jsonl",
    "npcCorporations.jsonl",
    "stationOperations.jsonl",
    "stationServices.jsonl",
    "types.jsonl",
    "groups.jsonl",
    "categories.jsonl"
  ]

  @ship_categories [2, 3, 6, 65]
  @batch 100

  def run(opts \\ []) do
    path =
      Keyword.get(opts, :sde) || Application.get_env(:ztripwire, :sde_path) || @default_sde

    force? = Keyword.get(opts, :force, false)
    strategy = opts |> Keyword.get(:strategy, :auto) |> normalize_strategy()
    dry_run? = Keyword.get(opts, :dry_run, false)

    with :ok <- require_file(path),
         {:ok, version} <- read_version(path) do
      if current?(version) and not force? do
        Log.emit(:info, %{event: "sde_sync_skipped", build_number: version.build_number})
        :skipped
      else
        sync(path, version, strategy, dry_run?)
      end
    end
  end

  defp normalize_strategy(strategy) when strategy in [:auto, :full, :incremental], do: strategy
  defp normalize_strategy("auto"), do: :auto
  defp normalize_strategy("full"), do: :full
  defp normalize_strategy("incremental"), do: :incremental
  defp normalize_strategy(_), do: :auto

  def parse_regions(entries) do
    Enum.flat_map(entries, fn entry ->
      with id when is_integer(id) <- entry["_key"],
           name when is_binary(name) <- name(entry) do
        [%{region_id: id, name: name, faction_id: entry["factionID"]}]
      else
        _ -> []
      end
    end)
  end

  def parse_constellations(entries) do
    Enum.flat_map(entries, fn entry ->
      with id when is_integer(id) <- entry["_key"],
           name when is_binary(name) <- name(entry) do
        [
          %{
            constellation_id: id,
            region_id: entry["regionID"],
            name: name,
            faction_id: entry["factionID"],
            wormhole_class_id: entry["wormholeClassID"]
          }
        ]
      else
        _ -> []
      end
    end)
  end

  def parse_factions(entries) do
    Enum.flat_map(entries, fn entry ->
      with id when is_integer(id) <- entry["_key"],
           name when is_binary(name) <- name(entry) do
        [%{faction_id: id, name: name}]
      else
        _ -> []
      end
    end)
  end

  def parse_gates(entries) do
    entries
    |> Enum.reduce(MapSet.new(), fn entry, acc ->
      from = entry["solarSystemID"]
      to = get_in(entry, ["destination", "solarSystemID"])

      if is_integer(from) and is_integer(to) and from != to do
        acc |> MapSet.put({from, to}) |> MapSet.put({to, from})
      else
        acc
      end
    end)
    |> Enum.map(fn {from, to} -> %{from_id: from, to_id: to} end)
    |> Enum.sort()
  end

  def parse_types(entries, groups, categories, referenced) do
    Enum.flat_map(entries, fn entry ->
      id = entry["_key"]
      group = Map.get(groups, entry["groupID"])
      keep? = MapSet.member?(referenced, id) or (group && group.category_id in @ship_categories)

      with true <- keep?,
           name when is_binary(name) <- name(entry) do
        [
          %{
            type_id: id,
            name: name,
            group_id: entry["groupID"],
            group_name: group && group.name,
            category_id: group && group.category_id,
            category_name: group && Map.get(categories, group.category_id)
          }
        ]
      else
        _ -> []
      end
    end)
  end

  def parse_stations(entries, operations, services, corporations, type_names) do
    Enum.flat_map(entries, fn entry ->
      station_id = entry["_key"]
      system = entry["solarSystemID"]

      if is_integer(station_id) and is_integer(system) do
        operation = Map.get(operations, entry["operationID"])

        [
          %{
            station_id: station_id,
            solar_system_id: system,
            owner_id: entry["ownerID"],
            owner_name: Map.get(corporations, entry["ownerID"]),
            operation: operation && operation.name,
            type_id: entry["typeID"],
            type_name: Map.get(type_names, entry["typeID"]),
            services: service_names(operation, services)
          }
        ]
      else
        []
      end
    end)
  end

  def parse_systems(entries, context) do
    Enum.flat_map(entries, fn entry ->
      with id when is_integer(id) <- entry["_key"],
           name when is_binary(name) <- name(entry) do
        star = Map.get(context.stars, id) || %{}

        [
          %{
            solar_system_id: id,
            name: name,
            security: as_float(entry["securityStatus"]),
            security_class: entry["securityClass"],
            region_id: entry["regionID"],
            constellation_id: entry["constellationID"],
            star_class: star[:spectral_class],
            temperature: as_float(star[:temperature]),
            luminosity: as_float(star[:luminosity]),
            radius: as_float(star[:radius]),
            planet_count: Map.get(context.planet_counts, id, 0),
            moon_count: Map.get(context.moon_counts, id, 0),
            belt_count: Map.get(context.belt_counts, id, 0),
            station_count: Map.get(context.station_counts, id, 0),
            effect: effect_name(Map.get(context.suns, id), context.effect_names),
            hub: entry["hub"] == true,
            border: entry["border"] == true,
            corridor: entry["corridor"] == true,
            regional: entry["regional"] == true,
            international: entry["international"] == true,
            position_x: as_float(get_in(entry, ["position2D", "x"])),
            position_y: as_float(get_in(entry, ["position2D", "y"]))
          }
        ]
      else
        _ -> []
      end
    end)
  end

  def system_counts(entries) do
    Enum.reduce(entries, %{}, fn entry, acc ->
      case entry["solarSystemID"] do
        id when is_integer(id) -> Map.update(acc, id, 1, &(&1 + 1))
        _ -> acc
      end
    end)
  end

  defp sync(path, version, strategy, dry_run?) do
    started = System.monotonic_time(:millisecond)

    with {:ok, dir} <- extract(path) do
      try do
        rows = build(dir)
        effective = effective_strategy(strategy)

        result =
          if dry_run? do
            diff_stats(rows)
          else
            case effective do
              :full -> write_full(rows, version)
              :incremental -> write_incremental(rows, version)
            end
          end

        case result do
          {:ok, stats} when dry_run? ->
            Log.emit(:info, %{
              event: "sde_sync_dry_run",
              build_number: version.build_number,
              strategy: effective,
              stats: stats,
              duration_ms: System.monotonic_time(:millisecond) - started
            })

            {:ok, stats}

          :ok ->
            Log.emit(:info, %{
              event: "sde_sync",
              build_number: version.build_number,
              strategy: effective,
              systems: length(rows.systems),
              gates: length(rows.gates),
              stations: length(rows.stations),
              types: length(rows.types),
              duration_ms: System.monotonic_time(:millisecond) - started
            })

            :ok

          {:ok, stats} ->
            Log.emit(:info, %{
              event: "sde_sync",
              build_number: version.build_number,
              strategy: effective,
              systems: length(rows.systems),
              gates: length(rows.gates),
              stations: length(rows.stations),
              types: length(rows.types),
              stats: stats,
              duration_ms: System.monotonic_time(:millisecond) - started
            })

            :ok

          {:error, reason} ->
            {:error, reason}
        end
      after
        File.rm_rf(dir)
      end
    end
  end

  defp effective_strategy(:auto) do
    case Repo.get(Version, 1, log: false) do
      %Version{} -> :incremental
      _ -> :full
    end
  rescue
    _ -> :full
  end

  defp effective_strategy(strategy), do: strategy

  defp build(dir) do
    categories = name_map(stream_entries(dir, "categories.jsonl"))
    groups = group_map(stream_entries(dir, "groups.jsonl"))

    regions = parse_regions(stream_entries(dir, "mapRegions.jsonl"))
    constellations = parse_constellations(stream_entries(dir, "mapConstellations.jsonl"))
    factions = parse_factions(stream_entries(dir, "factions.jsonl"))

    planet_counts = system_counts(stream_entries(dir, "mapPlanets.jsonl"))
    moon_counts = system_counts(stream_entries(dir, "mapMoons.jsonl"))
    belt_counts = system_counts(stream_entries(dir, "mapAsteroidBelts.jsonl"))

    suns = sun_map(stream_entries(dir, "mapSecondarySuns.jsonl"))
    station_entries = Enum.to_list(stream_entries(dir, "npcStations.jsonl"))
    operations = operation_map(stream_entries(dir, "stationOperations.jsonl"))
    services = name_map(stream_entries(dir, "stationServices.jsonl"), "serviceName")
    corporations = name_map(stream_entries(dir, "npcCorporations.jsonl"))

    types =
      stream_entries(dir, "types.jsonl")
      |> parse_types(groups, categories, referenced_type_ids(station_entries, suns))

    type_names = Map.new(types, &{&1.type_id, &1.name})
    stations = parse_stations(station_entries, operations, services, corporations, type_names)

    stars = star_map(stream_entries(dir, "mapStars.jsonl"))

    systems =
      parse_systems(stream_entries(dir, "mapSolarSystems.jsonl"), %{
        stars: stars,
        suns: suns,
        effect_names: type_names,
        planet_counts: planet_counts,
        moon_counts: moon_counts,
        belt_counts: belt_counts,
        station_counts: Enum.frequencies_by(stations, & &1.solar_system_id)
      })

    %{
      regions: regions,
      constellations: constellations,
      factions: factions,
      types: types,
      systems: systems,
      gates: parse_gates(stream_entries(dir, "mapStargates.jsonl")),
      stations: stations
    }
  end

  defp write_full(rows, version) do
    result =
      Repo.transaction(fn ->
        Repo.delete_all(Version, log: false)
        Repo.delete_all(SdeSystem, log: false)
        Repo.delete_all(Gate, log: false)
        Repo.delete_all(Station, log: false)
        Repo.delete_all(Type, log: false)
        Repo.delete_all(Region, log: false)
        Repo.delete_all(Constellation, log: false)
        Repo.delete_all(Faction, log: false)

        insert_all(Region, rows.regions)
        insert_all(Constellation, rows.constellations)
        insert_all(Faction, rows.factions)
        insert_all(Type, rows.types)
        insert_all(SdeSystem, rows.systems)
        insert_all(Gate, rows.gates)
        insert_all(Station, rows.stations)

        Repo.insert_all(
          Version,
          [
            %{
              id: 1,
              build_number: version.build_number,
              release_date: version.release_date,
              synced_at: DateTime.utc_now() |> DateTime.truncate(:second)
            }
          ],
          log: false
        )
      end)

    case result do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {:write, reason}}
    end
  end

  defp write_incremental(rows, version) do
    with {:ok, stats} <- diff_stats(rows),
         :ok <- apply_diffs(rows, stats) do
      upsert_version(version)
      {:ok, stats}
    end
  end

  defp diff_stats(rows) do
    {:ok,
     %{
       regions: diff_table(Region, rows.regions, :region_id),
       constellations: diff_table(Constellation, rows.constellations, :constellation_id),
       factions: diff_table(Faction, rows.factions, :faction_id),
       types: diff_table(Type, rows.types, :type_id),
       systems: diff_table(SdeSystem, rows.systems, :solar_system_id),
       stations: diff_table(Station, rows.stations, :station_id),
       gates: diff_gates(rows.gates)
     }}
  rescue
    e -> {:error, {:diff, e}}
  end

  defp diff_table(schema, rows, pk) do
    existing =
      schema
      |> Repo.all(log: false)
      |> Map.new(fn record -> {Map.get(record, pk), record} end)

    new_map = Map.new(rows, fn row -> {Map.get(row, pk), row} end)
    existing_keys = MapSet.new(Map.keys(existing))
    new_keys = MapSet.new(Map.keys(new_map))

    to_insert_keys = MapSet.difference(new_keys, existing_keys)
    to_delete_keys = MapSet.difference(existing_keys, new_keys)

    to_update_keys =
      MapSet.intersection(new_keys, existing_keys)
      |> Enum.filter(fn key ->
        row = Map.get(new_map, key)
        record = Map.get(existing, key)
        record_map = record |> Map.from_struct() |> Map.take(Map.keys(row))
        record_map != row
      end)

    %{
      inserted: MapSet.size(to_insert_keys),
      updated: length(to_update_keys),
      deleted: MapSet.size(to_delete_keys),
      upsert_rows:
        Enum.map(MapSet.to_list(to_insert_keys) ++ to_update_keys, &Map.get(new_map, &1)),
      delete_keys: MapSet.to_list(to_delete_keys)
    }
  end

  defp diff_gates(rows) do
    existing =
      Gate
      |> Repo.all(log: false)
      |> Map.new(fn record -> {{record.from_id, record.to_id}, record.id} end)

    new_keys = MapSet.new(rows, fn row -> {row.from_id, row.to_id} end)
    existing_keys = MapSet.new(Map.keys(existing))

    to_insert_keys = MapSet.difference(new_keys, existing_keys)
    to_delete_keys = MapSet.difference(existing_keys, new_keys)

    to_insert_rows =
      to_insert_keys
      |> MapSet.to_list()
      |> Enum.map(fn {from_id, to_id} -> %{from_id: from_id, to_id: to_id} end)

    delete_ids = Enum.map(MapSet.to_list(to_delete_keys), &Map.get(existing, &1))

    %{
      inserted: MapSet.size(to_insert_keys),
      updated: 0,
      deleted: length(delete_ids),
      upsert_rows: to_insert_rows,
      delete_ids: delete_ids
    }
  end

  defp apply_diffs(_rows, stats) do
    with :ok <- apply_table(Region, stats.regions, :region_id),
         :ok <- apply_table(Constellation, stats.constellations, :constellation_id),
         :ok <- apply_table(Faction, stats.factions, :faction_id),
         :ok <- apply_table(Type, stats.types, :type_id),
         :ok <- apply_table(SdeSystem, stats.systems, :solar_system_id),
         :ok <- apply_table(Station, stats.stations, :station_id),
         :ok <- apply_gates(stats.gates) do
      :ok
    end
  end

  defp apply_table(_schema, %{upsert_rows: [], delete_keys: []}, _pk), do: :ok

  defp apply_table(schema, %{upsert_rows: upserts, delete_keys: deletes}, pk) do
    result =
      Repo.transaction(fn ->
        unless upserts == [] do
          replace_fields =
            upserts
            |> hd()
            |> Map.keys()
            |> Enum.reject(&(&1 == pk))

          upserts
          |> Enum.chunk_every(@batch)
          |> Enum.each(fn chunk ->
            Repo.insert_all(
              schema,
              chunk,
              Ztripwire.Repo.Upsert.conflict_options({:replace, replace_fields}, pk) ++
                [log: false]
            )
          end)
        end

        unless deletes == [] do
          deletes
          |> Enum.chunk_every(500)
          |> Enum.each(fn chunk ->
            Repo.delete_all(from(r in schema, where: field(r, ^pk) in ^chunk), log: false)
          end)
        end
      end)

    case result do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {:write, reason}}
    end
  end

  defp apply_gates(%{upsert_rows: [], delete_ids: []}), do: :ok

  defp apply_gates(%{upsert_rows: upserts, delete_ids: delete_ids}) do
    result =
      Repo.transaction(fn ->
        unless upserts == [] do
          upserts
          |> Enum.chunk_every(@batch)
          |> Enum.each(fn chunk ->
            Repo.insert_all(Gate, chunk,
              on_conflict: :nothing,
              conflict_target: [:from_id, :to_id],
              log: false
            )
          end)
        end

        unless delete_ids == [] do
          delete_ids
          |> Enum.chunk_every(500)
          |> Enum.each(fn chunk ->
            Repo.delete_all(from(g in Gate, where: g.id in ^chunk), log: false)
          end)
        end
      end)

    case result do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, {:write, reason}}
    end
  end

  defp upsert_version(version) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    attrs = %{
      build_number: version.build_number,
      release_date: version.release_date,
      synced_at: now
    }

    case Repo.get(Version, 1, log: false) do
      nil -> Repo.insert_all(Version, [Map.put(attrs, :id, 1)], log: false)
      _ -> Repo.update_all(Version, set: Map.to_list(attrs), log: false)
    end

    :ok
  end

  defp insert_all(schema, rows) do
    rows
    |> Enum.chunk_every(@batch)
    |> Enum.each(fn chunk -> Repo.insert_all(schema, chunk, log: false) end)
  end

  def stream_entries(dir, file) do
    path = Path.join(dir, file)

    if File.regular?(path) do
      path
      |> File.stream!(:line, [])
      |> Stream.flat_map(&decode/1)
    else
      []
    end
  end

  defp decode(line) do
    case Jason.decode(line) do
      {:ok, map} when is_map(map) -> [map]
      _ -> []
    end
  end

  def name_map(entries, field \\ "name") do
    Enum.reduce(entries, %{}, fn entry, acc ->
      value = get_in(entry, [field, "en"])

      if is_integer(entry["_key"]) and is_binary(value) do
        Map.put(acc, entry["_key"], value)
      else
        acc
      end
    end)
  end

  def group_map(entries) do
    Enum.reduce(entries, %{}, fn entry, acc ->
      if is_integer(entry["_key"]) do
        Map.put(acc, entry["_key"], %{
          name: name(entry),
          category_id: entry["categoryID"]
        })
      else
        acc
      end
    end)
  end

  defp operation_map(entries) do
    Enum.reduce(entries, %{}, fn entry, acc ->
      if is_integer(entry["_key"]) do
        Map.put(acc, entry["_key"], %{
          name: get_in(entry, ["operationName", "en"]),
          services: entry["services"] || []
        })
      else
        acc
      end
    end)
  end

  def sun_map(entries) do
    Enum.reduce(entries, %{}, fn entry, acc ->
      system = entry["solarSystemID"]

      if is_integer(system) and not Map.has_key?(acc, system) do
        Map.put(acc, system, %{
          type_id: entry["typeID"],
          beacon_id: entry["effectBeaconTypeID"]
        })
      else
        acc
      end
    end)
  end

  defp star_map(entries) do
    Enum.reduce(entries, %{}, fn entry, acc ->
      case entry["solarSystemID"] do
        id when is_integer(id) ->
          statistics = entry["statistics"] || %{}

          Map.put(acc, id, %{
            spectral_class: statistics["spectralClass"],
            temperature: as_float(statistics["temperature"]),
            luminosity: as_float(statistics["luminosity"]),
            radius: as_float(entry["radius"])
          })

        _ ->
          acc
      end
    end)
  end

  def referenced_type_ids(stations, suns) do
    station_ids = Enum.map(stations, & &1["typeID"])
    sun_ids = Enum.map(suns, fn {_system, sun} -> sun.type_id end)

    (station_ids ++ sun_ids)
    |> Enum.filter(&is_integer/1)
    |> MapSet.new()
  end

  defp effect_name(%{type_id: type_id}, names) when is_integer(type_id),
    do: Map.get(names, type_id)

  defp effect_name(_sun, _names), do: nil

  defp service_names(nil, _services), do: []

  defp service_names(%{services: ids}, services) do
    ids
    |> List.wrap()
    |> Enum.map(&Map.get(services, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.sort()
  end

  defp name(entry), do: get_in(entry, ["name", "en"])

  defp as_float(value) when is_number(value), do: value * 1.0
  defp as_float(_value), do: nil

  defp require_file(path) do
    if File.regular?(path), do: :ok, else: {:error, {:missing_sde, path}}
  end

  defp read_version(path) do
    case :zip.unzip(String.to_charlist(path), [:memory, {:file_list, [~c"_sde.jsonl"]}]) do
      {:ok, [{_name, data}]} ->
        case Jason.decode(data) do
          {:ok, %{"buildNumber" => build} = entry} when is_integer(build) ->
            {:ok, %{build_number: build, release_date: entry["releaseDate"]}}

          _ ->
            {:error, :invalid_version}
        end

      _ ->
        {:error, :invalid_version}
    end
  end

  defp current?(version) do
    case Repo.get(Version, 1, log: false) do
      %Version{build_number: build} -> build == version.build_number
      _ -> false
    end
  rescue
    _ -> false
  end

  defp extract(path) do
    with {:ok, names} <- archive_names(path) do
      case Enum.reject(@required, &(&1 in names)) do
        [] ->
          dir = Path.join("tmp", "sde-sync-#{System.unique_integer([:positive, :monotonic])}")
          File.mkdir_p!(dir)
          wanted = Enum.filter(@files, &(&1 in names))

          options = [
            {:file_list, Enum.map(wanted, &String.to_charlist/1)},
            {:cwd, String.to_charlist(dir)}
          ]

          case :zip.extract(String.to_charlist(path), options) do
            {:ok, _} ->
              {:ok, dir}

            error ->
              File.rm_rf(dir)
              {:error, {:extract, error}}
          end

        missing ->
          {:error, {:missing_files, missing}}
      end
    end
  end

  defp archive_names(path) do
    case :zip.list_dir(String.to_charlist(path)) do
      {:ok, listing} ->
        {:ok,
         Enum.flat_map(listing, fn
           {:zip_file, name, _, _, _, _} -> [to_string(name)]
           _ -> []
         end)}

      error ->
        {:error, {:list, error}}
    end
  end
end
