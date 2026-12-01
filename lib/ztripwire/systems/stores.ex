defmodule Ztripwire.Systems.Catalog do
  use GenServer

  alias Ztripwire.Log

  @table __MODULE__
  @sde_file ~c"mapSolarSystems.jsonl"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def search(query, limit \\ 8)

  def search(query, limit) when is_binary(query) do
    q = query |> String.trim() |> String.downcase()

    if q == "" do
      []
    else
      fold_rows(
        fn
          {id, name, security, lower}, acc ->
            if String.contains?(lower, q) do
              [
                {if(String.starts_with?(lower, q), do: 0, else: 1), lower, id, name, security}
                | acc
              ]
            else
              acc
            end
        end,
        []
      )
      |> Enum.sort()
      |> Enum.take(limit)
      |> Enum.map(fn {_rank, _lower, id, name, security} ->
        %{solar_system_id: id, name: name, security: security}
      end)
    end
  end

  def search(_query, _limit), do: []

  def find(name) when is_binary(name) do
    q = name |> String.trim() |> String.downcase()

    if q == "" do
      nil
    else
      fold_rows(
        fn
          {id, sys_name, security, lower}, acc ->
            acc || if(lower == q, do: %{solar_system_id: id, name: sys_name, security: security})
        end,
        nil
      )
    end
  end

  def find(_name), do: nil

  def get(solar_system_id) when is_integer(solar_system_id) do
    if table?() do
      case :ets.lookup(@table, solar_system_id) do
        [{^solar_system_id, name, security, _lower}] ->
          %{solar_system_id: solar_system_id, name: name, security: security}

        [] ->
          nil
      end
    end
  end

  def get(_solar_system_id), do: nil

  def put_systems(entries) when is_list(entries) do
    GenServer.call(__MODULE__, {:put_systems, entries})
  end

  def clear do
    GenServer.call(__MODULE__, :clear)
  end

  def loaded? do
    table?() and :ets.info(@table, :size) > 0
  end

  @impl true
  def init(opts) do
    path = Keyword.get(opts, :path, configured_path())
    :ets.new(@table, [:named_table, :set, :protected, read_concurrency: true])
    load(path)
    {:ok, %{path: path}}
  end

  @impl true
  def handle_call({:put_systems, entries}, _from, state) do
    :ets.delete_all_objects(@table)
    :ets.insert(@table, Enum.map(entries, &row/1))
    {:reply, :ok, state}
  end

  def handle_call(:clear, _from, state) do
    :ets.delete_all_objects(@table)
    {:reply, :ok, state}
  end

  defp row(entry) do
    id = Map.fetch!(entry, :solar_system_id)
    name = Map.fetch!(entry, :name)
    {id, name, Map.get(entry, :security), String.downcase(name)}
  end

  defp configured_path do
    :ztripwire
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:path)
  end

  defp load(nil), do: :ok

  defp load(path) do
    with {:ok, data} <- read(path) do
      systems = decode(data)
      :ets.insert(@table, systems)
      Log.emit(:info, %{event: "system_catalog_loaded", systems: length(systems)})
    else
      _ -> :ok
    end
  end

  defp read(path) when is_binary(path) do
    cond do
      not File.exists?(path) -> :error
      String.ends_with?(path, ".zip") -> unzip(path)
      true -> File.read(path)
    end
  end

  defp read(_path), do: :error

  defp unzip(path) do
    case :zip.unzip(String.to_charlist(path), [:memory, {:file_list, [@sde_file]}]) do
      {:ok, [{_name, data}]} -> {:ok, data}
      _ -> :error
    end
  end

  defp decode(data) when is_binary(data) do
    data
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case Jason.decode(line) do
        {:ok, %{"_key" => id, "name" => %{"en" => name}, "securityStatus" => security}}
        when is_integer(id) ->
          [{id, name, security, String.downcase(name)}]

        _ ->
          []
      end
    end)
  end

  defp fold_rows(fun, acc) do
    if table?(), do: :ets.foldl(fun, acc, @table), else: acc
  end

  defp table?, do: table?(@table)

  defp table?(table), do: :ets.whereis(table) != :undefined
end

defmodule Ztripwire.Systems.Gates do
  use GenServer

  alias Ztripwire.Log

  @table __MODULE__
  @sde_file ~c"mapStargates.jsonl"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def neighbors(solar_system_id) when is_integer(solar_system_id) do
    if table?() do
      @table
      |> :ets.lookup(solar_system_id)
      |> Enum.map(fn {_id, neighbor} -> neighbor end)
      |> Enum.uniq()
      |> Enum.sort()
    else
      []
    end
  end

  def neighbors(_solar_system_id), do: []

  def put_stargates(links) when is_list(links) do
    GenServer.call(__MODULE__, {:put_stargates, links})
  end

  def clear do
    GenServer.call(__MODULE__, :clear)
  end

  def loaded? do
    table?() and :ets.info(@table, :size) > 0
  end

  @impl true
  def init(opts) do
    path = Keyword.get(opts, :path, configured_path())
    :ets.new(@table, [:named_table, :bag, :protected, read_concurrency: true])
    load(path)
    {:ok, %{path: path}}
  end

  @impl true
  def handle_call({:put_stargates, links}, _from, state) do
    :ets.delete_all_objects(@table)
    insert_links(links)
    {:reply, :ok, state}
  end

  def handle_call(:clear, _from, state) do
    :ets.delete_all_objects(@table)
    {:reply, :ok, state}
  end

  defp insert_links(links) do
    rows =
      Enum.flat_map(links, fn
        {from, to} when is_integer(from) and is_integer(to) -> [{from, to}, {to, from}]
        _ -> []
      end)

    :ets.insert(@table, rows)
  end

  defp configured_path do
    :ztripwire
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:path)
  end

  defp load(nil), do: :ok

  defp load(path) do
    with {:ok, data} <- read(path) do
      links = decode(data)
      insert_links(links)
      Log.emit(:info, %{event: "gate_data_loaded", links: length(links)})
    else
      _ -> :ok
    end
  end

  defp read(path) when is_binary(path) do
    cond do
      not File.exists?(path) -> :error
      String.ends_with?(path, ".zip") -> unzip(path)
      true -> File.read(path)
    end
  end

  defp read(_path), do: :error

  defp unzip(path) do
    case :zip.unzip(String.to_charlist(path), [:memory, {:file_list, [@sde_file]}]) do
      {:ok, [{_name, data}]} -> {:ok, data}
      _ -> :error
    end
  end

  defp decode(data) when is_binary(data) do
    data
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case Jason.decode(line) do
        {:ok, %{"solarSystemID" => from, "destination" => %{"solarSystemID" => to}}}
        when is_integer(from) and is_integer(to) ->
          [{from, to}]

        _ ->
          []
      end
    end)
  end

  defp table?, do: :ets.whereis(@table) != :undefined
end

defmodule Ztripwire.Systems.BlueLoot do
  alias Ztripwire.Systems
  alias Ztripwire.Systems.{Catalog, Gates}

  @buyer_ids [
    30_000_017,
    30_000_040,
    30_000_041,
    30_000_055,
    30_000_072,
    30_000_053,
    30_000_074,
    30_000_160,
    30_000_162,
    30_000_163,
    30_000_196,
    30_000_197,
    30_000_164,
    30_000_181,
    30_000_187,
    30_000_133,
    30_000_159,
    30_000_903,
    30_000_905,
    30_001_002,
    30_001_013,
    30_001_021,
    30_001_026,
    30_001_032,
    30_001_038,
    30_001_045,
    30_001_290,
    30_001_359,
    30_001_390,
    30_001_361,
    30_001_397,
    30_001_395,
    30_001_391,
    30_001_676,
    30_001_679,
    30_001_677,
    30_001_840,
    30_001_842,
    30_001_847,
    30_001_848,
    30_001_852,
    30_001_854,
    30_001_855,
    30_001_858,
    30_001_866,
    30_001_868,
    30_001_873,
    30_001_874,
    30_001_881,
    30_001_883,
    30_001_894,
    30_001_896,
    30_001_897,
    30_001_901,
    30_001_902,
    30_001_907,
    30_001_914,
    30_001_918,
    30_001_922,
    30_001_931,
    30_001_932,
    30_001_938,
    30_001_946,
    30_001_951,
    30_001_952,
    30_001_958,
    30_001_959,
    30_001_961,
    30_001_939,
    30_001_978,
    30_002_415,
    30_002_418,
    30_002_414,
    30_002_558,
    30_002_559,
    30_002_560,
    30_002_568,
    30_002_569,
    30_002_571,
    30_002_572,
    30_002_769,
    30_002_815,
    30_002_816,
    30_002_771,
    30_002_800,
    30_002_975,
    30_002_977,
    30_002_980,
    30_002_988,
    30_002_993,
    30_002_992,
    30_003_017,
    30_003_018,
    30_003_024,
    30_003_030,
    30_003_048,
    30_003_055,
    30_003_025,
    30_003_029,
    30_003_053,
    30_003_271,
    30_003_275,
    30_003_279,
    30_003_280,
    30_003_281,
    30_003_283,
    30_003_284,
    30_003_287,
    30_003_305,
    30_003_307,
    30_003_312,
    30_003_317,
    30_003_318,
    30_003_321,
    30_003_322,
    30_003_324,
    30_003_329,
    30_003_333,
    30_003_335,
    30_003_338,
    30_003_339,
    30_003_342,
    30_003_344,
    30_003_361,
    30_003_363,
    30_002_058,
    30_002_065,
    30_002_067,
    30_003_394,
    30_003_404,
    30_003_412,
    30_003_447,
    30_003_449,
    30_003_467,
    30_003_469,
    30_003_389,
    30_003_402,
    30_003_413,
    30_003_409,
    30_002_059,
    30_002_190,
    30_002_252,
    30_003_553,
    30_003_554,
    30_003_555,
    30_003_556,
    30_002_191,
    30_002_193,
    30_002_187,
    30_004_077,
    30_004_078,
    30_004_079,
    30_004_084,
    30_004_111,
    30_004_112,
    30_004_114,
    30_004_083,
    30_004_239,
    30_004_240,
    30_004_241,
    30_004_288,
    30_004_291,
    30_004_296,
    30_004_621,
    30_004_623,
    30_005_010,
    30_005_011,
    30_005_020,
    30_005_009,
    30_005_018,
    30_005_017,
    30_005_030,
    30_005_031,
    30_005_034,
    30_005_035,
    30_005_039,
    30_005_040,
    30_005_043,
    30_005_052,
    30_005_054,
    30_005_276,
    30_005_275
  ]

  @buyers MapSet.new(@buyer_ids)

  def nearest(solar_system_id) when is_integer(solar_system_id) do
    cond do
      MapSet.member?(@buyers, solar_system_id) -> buyer(solar_system_id, 0)
      solar_system_id >= 31_000_000 -> nil
      not Gates.loaded?() -> nil
      true -> search(solar_system_id)
    end
  end

  def nearest(_), do: nil

  defp search(start) do
    bfs(:queue.from_list([{start, 0}]), MapSet.new([start]))
  end

  defp bfs(queue, seen) do
    case :queue.out(queue) do
      {{:value, {solar_system_id, jumps}}, rest} ->
        if MapSet.member?(@buyers, solar_system_id) do
          buyer(solar_system_id, jumps)
        else
          {queue, seen} =
            solar_system_id
            |> Gates.neighbors()
            |> Enum.reject(&MapSet.member?(seen, &1))
            |> Enum.reduce({rest, seen}, fn neighbor, {queue, seen} ->
              {:queue.in({neighbor, jumps + 1}, queue), MapSet.put(seen, neighbor)}
            end)

          bfs(queue, seen)
        end

      {:empty, _queue} ->
        nil
    end
  end

  defp buyer(solar_system_id, jumps) do
    %{solar_system_id: solar_system_id, name: buyer_name(solar_system_id), jumps: jumps}
  end

  defp buyer_name(solar_system_id) do
    case Catalog.get(solar_system_id) do
      %{name: name} when is_binary(name) and name != "" -> name
      _ -> Systems.name_for(solar_system_id)
    end
  end
end
