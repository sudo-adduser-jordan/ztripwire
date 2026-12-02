defmodule Ztripwire.Sde.Store do
  use GenServer

  alias Ztripwire.Log
  alias Ztripwire.Sde.Extract
  alias Ztripwire.Sde.Sync

  @systems __MODULE__.Systems
  @constellations __MODULE__.Constellations
  @regions __MODULE__.Regions
  @types __MODULE__.Types

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def system(solar_system_id) when is_integer(solar_system_id) do
    lookup(@systems, solar_system_id)
  end

  def system(_), do: nil

  def constellation(constellation_id) when is_integer(constellation_id) do
    lookup(@constellations, constellation_id)
  end

  def constellation(_), do: nil

  def region(region_id) when is_integer(region_id) do
    lookup(@regions, region_id)
  end

  def region(_), do: nil

  def type(type_id) when is_integer(type_id) do
    lookup(@types, type_id)
  end

  def type(_), do: nil

  def put_systems(rows) when is_list(rows) do
    GenServer.call(__MODULE__, {:put, @systems, rows, :solar_system_id})
  end

  def put_constellations(rows) when is_list(rows) do
    GenServer.call(__MODULE__, {:put, @constellations, rows, :constellation_id})
  end

  def put_regions(rows) when is_list(rows) do
    GenServer.call(__MODULE__, {:put, @regions, rows, :region_id})
  end

  def put_types(rows) when is_list(rows) do
    GenServer.call(__MODULE__, {:put, @types, rows, :type_id})
  end

  def refresh(dir) when is_binary(dir) do
    GenServer.call(__MODULE__, {:refresh, dir}, 120_000)
  end

  def clear do
    GenServer.call(__MODULE__, :clear)
  end

  def loaded? do
    case :ets.whereis(@systems) do
      :undefined -> false
      _ -> :ets.info(@systems, :size) > 0
    end
  end

  @impl true
  def init(opts) do
    config = Application.get_env(:ztripwire, __MODULE__, [])
    dir = Keyword.get(opts, :dir, Keyword.get(config, :dir))
    zip = Keyword.get(opts, :zip, Keyword.get(config, :zip))

    for table <- [@systems, @constellations, @regions, @types] do
      :ets.new(table, [:named_table, :set, :protected, read_concurrency: true])
    end

    boot(dir, zip)
    {:ok, %{dir: dir, zip: zip}}
  end

  @impl true
  def handle_call({:put, table, rows, key}, _from, state) do
    :ets.delete_all_objects(table)
    insert_all(table, rows, key)
    {:reply, :ok, state}
  end

  def handle_call(:clear, _from, state) do
    for table <- [@systems, @constellations, @regions, @types] do
      :ets.delete_all_objects(table)
    end

    {:reply, :ok, state}
  end

  def handle_call({:refresh, dir}, _from, state) do
    {:reply, load_dir(dir), %{state | dir: dir}}
  end

  defp boot(dir, zip) do
    case Extract.run(zip, dir) do
      :ok -> Log.emit(:info, %{event: "sde_extracted", dir: dir})
      :skipped -> :ok
      {:error, _} -> :ok
    end

    case load_dir(dir) do
      {:ok, stats} -> Log.emit(:info, Map.put(stats, :event, "sde_store_loaded"))
      {:error, _} -> :ok
    end
  end

  defp load_dir(dir) when is_binary(dir) do
    if File.dir?(dir) do
      categories = Sync.name_map(stream_entries(dir, "categories.jsonl"))
      groups = Sync.group_map(stream_entries(dir, "groups.jsonl"))
      regions = Sync.parse_regions(stream_entries(dir, "mapRegions.jsonl"))
      constellations = Sync.parse_constellations(stream_entries(dir, "mapConstellations.jsonl"))
      suns = Sync.sun_map(stream_entries(dir, "mapSecondarySuns.jsonl"))
      station_entries = Enum.to_list(stream_entries(dir, "npcStations.jsonl"))

      types =
        Sync.parse_types(
          stream_entries(dir, "types.jsonl"),
          groups,
          categories,
          Sync.referenced_type_ids(station_entries, suns)
        )

      type_names = Map.new(types, fn row -> {row.type_id, row.name} end)

      systems =
        Sync.parse_systems(stream_entries(dir, "mapSolarSystems.jsonl"), %{
          stars: %{},
          suns: suns,
          effect_names: type_names,
          planet_counts: %{},
          moon_counts: %{},
          belt_counts: %{},
          station_counts: Sync.system_counts(station_entries)
        })

      insert_all(@regions, regions, :region_id)
      insert_all(@constellations, constellations, :constellation_id)
      insert_all(@types, types, :type_id)
      insert_all(@systems, systems, :solar_system_id)

      {:ok,
       %{
         systems: length(systems),
         constellations: length(constellations),
         regions: length(regions),
         types: length(types)
       }}
    else
      {:error, :missing_dir}
    end
  end

  defp load_dir(_), do: {:error, :missing_dir}

  defp stream_entries(dir, file) do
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

  defp insert_all(_table, [], _key), do: :ok

  defp insert_all(table, rows, key) do
    :ets.insert(table, Enum.map(rows, fn row -> {Map.fetch!(row, key), row} end))
  end

  defp lookup(table, id) do
    if :ets.whereis(table) == :undefined do
      nil
    else
      case :ets.lookup(table, id) do
        [{^id, row}] -> row
        [] -> nil
      end
    end
  end
end
