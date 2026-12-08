defmodule Ztripwire.Mapping do
  import Ecto.Query

  alias Ztripwire.Accounts
  alias Ztripwire.Accounts.Character

  alias Ztripwire.Mapping.{
    Comment,
    Flare,
    MapConnection,
    MapSystem,
    MapViewSystem,
    Signature,
    SystemActivity,
    SystemStat,
    WormholeSignatures
  }

  alias Ztripwire.Mapping.Map, as: ChainMap

  alias Ztripwire.Repo
  alias Ztripwire.Signatures, as: SigParser
  alias Ztripwire.Systems
  alias Ztripwire.Mapping.Layout
  alias Ztripwire.Mapping.Links

  def get_map!(id), do: Repo.get!(ChainMap, id)

  def get_map(id), do: Repo.get(ChainMap, id)

  def list_maps_for_mask(mask_id) do
    Repo.all(from(m in ChainMap, where: m.mask_id == ^mask_id, order_by: [asc: m.id]))
  end

  def create_map(attrs) do
    %ChainMap{}
    |> ChainMap.changeset(attrs)
    |> Repo.insert()
  end

  def update_map(%ChainMap{} = map, attrs) do
    map
    |> ChainMap.changeset(attrs)
    |> Repo.update()
  end

  @thera_solar_system_id 31_000_005
  @thera_name "Thera"
  @jita_solar_system_id 30_000_142
  @gate_hole_type "GATE"

  @welcome_shortcuts """
  # Shortcuts

  - <kbd>Escape</kbd> — toggle settings
  - <kbd>Ctrl</kbd> + <kbd>V</kbd> — paste scans
  """

  def thera_solar_system_id, do: @thera_solar_system_id
  def thera_name, do: @thera_name
  def gate_hole_type, do: @gate_hole_type

  def gate_connection?(%{source: "gate"}), do: true
  def gate_connection?(%{hole_type: @gate_hole_type}), do: true
  def gate_connection?(_connection), do: false

  def ensure_chain_system(%ChainMap{} = view, attrs) do
    solar_id = attrs[:solar_system_id] || attrs["solar_system_id"]

    case Repo.get_by(MapSystem, mask_id: view.mask_id, solar_system_id: solar_id) do
      %MapSystem{} = system ->
        unhide_systems([system.id])
        ensure_view_position(view, system)
        {:ok, %{system | hidden_at: nil}, false}

      nil ->
        position = %{x: 460.0, y: 300.0}

        case add_system_to_map(view, Map.merge(%{x: position.x, y: position.y}, attrs)) do
          {:ok, system} -> {:ok, system, true}
          error -> error
        end
    end
  end

  def list_systems(mask_id) do
    Repo.all(from(s in MapSystem, where: s.mask_id == ^mask_id, order_by: [asc: s.id]))
  end

  def list_visible_systems(mask_id) do
    Repo.all(
      from(s in MapSystem,
        where: s.mask_id == ^mask_id and is_nil(s.hidden_at),
        order_by: [asc: s.id]
      )
    )
  end

  def list_chain_systems(%ChainMap{} = view, true) do
    view
    |> view_systems(false)
    |> with_view_positions(view)
  end

  def list_chain_systems(%ChainMap{} = view, _show_all) do
    systems = view |> view_systems(true) |> with_view_positions(view)

    case home_system_id(view) do
      nil ->
        systems

      home_id ->
        reachable = reachable_system_ids(view.mask_id, home_id)
        Enum.filter(systems, &(MapSet.member?(reachable, &1.id) or &1.detached))
    end
  end

  defp view_systems(%ChainMap{} = view, visible_only?) do
    query =
      from(s in MapSystem,
        where: s.mask_id == ^view.mask_id,
        order_by: [asc: s.id]
      )

    query =
      if visible_only? do
        from(s in query, where: is_nil(s.hidden_at))
      else
        query
      end

    Repo.all(query)
  end

  defp with_view_positions(systems, %ChainMap{} = view) do
    positions =
      Repo.all(
        from(p in MapViewSystem,
          where: p.map_id == ^view.id,
          select: {p.map_system_id, p.x, p.y}
        )
      )
      |> Map.new(fn {id, x, y} -> {id, {x, y}} end)

    Enum.map(systems, fn system ->
      case Map.get(positions, system.id) do
        {x, y} -> %{system | x: x, y: y}
        nil -> system
      end
    end)
  end

  def view_positions(%ChainMap{} = view) do
    Repo.all(
      from(p in MapViewSystem,
        where: p.map_id == ^view.id,
        select: {p.map_system_id, p.x, p.y}
      )
    )
    |> Map.new(fn {id, x, y} -> {id, {x, y}} end)
  end

  def put_view_positions(%ChainMap{} = view, positions) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    Enum.each(positions, fn {system_id, %{x: x, y: y}} ->
      attrs = %{map_id: view.id, map_system_id: system_id, x: x, y: y}

      case Repo.get_by(MapViewSystem, map_id: view.id, map_system_id: system_id) do
        nil ->
          %MapViewSystem{}
          |> MapViewSystem.changeset(attrs)
          |> Repo.insert(
            Ztripwire.Repo.Upsert.conflict_options(:nothing, [:map_id, :map_system_id])
          )

        %MapViewSystem{} = position ->
          position
          |> Ecto.Changeset.change(x: x, y: y, updated_at: now)
          |> Repo.update()
      end
    end)

    {:ok, nil}
  end

  defp ensure_view_position(%ChainMap{} = view, %MapSystem{} = system) do
    if Repo.get_by(MapViewSystem, map_id: view.id, map_system_id: system.id) do
      :ok
    else
      %MapViewSystem{}
      |> MapViewSystem.changeset(%{
        map_id: view.id,
        map_system_id: system.id,
        x: system.x,
        y: system.y
      })
      |> Repo.insert(Ztripwire.Repo.Upsert.conflict_options(:nothing, [:map_id, :map_system_id]))
    end

    :ok
  end

  def get_system!(id), do: Repo.get!(MapSystem, id)

  def get_system(id), do: Repo.get(MapSystem, id)

  def get_system_by_solar(mask_id, solar_system_id) do
    Repo.one(
      from(s in MapSystem,
        where: s.mask_id == ^mask_id and s.solar_system_id == ^solar_system_id
      )
    )
  end

  def list_connections(mask_id) do
    Repo.all(
      from(c in MapConnection,
        where: c.mask_id == ^mask_id,
        preload: [:from_system, :to_system],
        order_by: [asc: c.id]
      )
    )
  end

  def list_connections_with_endpoints(mask_id) do
    mask_id
    |> list_connections()
    |> Enum.map(fn conn -> {conn, conn.from_system, conn.to_system} end)
  end

  defdelegate node_size, to: Ztripwire.Mapping.Layout
  defdelegate default_zoom, to: Ztripwire.Mapping.Layout
  defdelegate zoom_for_scale(scale), to: Ztripwire.Mapping.Layout
  def view_size(zoom \\ Layout.default_zoom()), do: Layout.view_size(zoom)

  def clamp_pan(systems, x, y, zoom \\ Layout.default_zoom()),
    do: Layout.clamp_pan(systems, x, y, zoom)

  def home_center(systems, map, zoom \\ Layout.default_zoom()),
    do: Layout.home_center(systems, map, zoom)

  def tree_layout(systems, connections, orientation \\ "down", spacing \\ 1.0, opts \\ []),
    do: Layout.tree_layout(systems, connections, orientation, spacing, opts)

  def tree_parents(systems, connections, opts \\ []),
    do: Layout.tree_parents(systems, connections, opts)

  def collapse_hidden_ids(systems, connections, collapsed_ids, opts \\ []),
    do: Layout.collapse_hidden_ids(systems, connections, collapsed_ids, opts)

  def collapse_hidden_counts(systems, connections, collapsed_ids, opts \\ []),
    do: Layout.collapse_hidden_counts(systems, connections, collapsed_ids, opts)

  defdelegate chain_home_id(systems, map), to: Ztripwire.Mapping.Layout

  def upsert_connection(mask_id, system_a_id, system_b_id, attrs \\ %{}) do
    case do_upsert_connection(mask_id, system_a_id, system_b_id, attrs) do
      {:ok, _, _} = ok ->
        unhide_component(mask_id, [system_a_id, system_b_id])
        ok

      error ->
        error
    end
  end

  defp do_upsert_connection(mask_id, system_a_id, system_b_id, attrs) do
    connection =
      Repo.one(
        from(c in MapConnection,
          where:
            c.mask_id == ^mask_id and
              ((c.from_system_id == ^system_a_id and c.to_system_id == ^system_b_id) or
                 (c.from_system_id == ^system_b_id and c.to_system_id == ^system_a_id))
        )
      )

    case connection do
      %MapConnection{} = conn ->
        case conn
             |> MapConnection.changeset(merge_attrs(attrs, %{mask_id: conn.mask_id}))
             |> Repo.update() do
          {:ok, updated} -> {:ok, updated, false}
          {:error, changeset} -> {:error, changeset}
        end

      nil ->
        changeset =
          %MapConnection{}
          |> MapConnection.changeset(
            merge_attrs(attrs, %{
              mask_id: mask_id,
              from_system_id: system_a_id,
              to_system_id: system_b_id
            })
          )

        case Repo.insert(changeset) do
          {:ok, conn} -> {:ok, Repo.preload(conn, [:from_system, :to_system]), true}
          error -> error
        end
    end
  end

  def connection_between(mask_id, system_a_id, system_b_id) do
    Repo.one(
      from(c in MapConnection,
        where:
          c.mask_id == ^mask_id and
            ((c.from_system_id == ^system_a_id and c.to_system_id == ^system_b_id) or
               (c.from_system_id == ^system_b_id and c.to_system_id == ^system_a_id))
      )
    )
  end

  def unhide_systems(system_ids) do
    Repo.update_all(from(s in MapSystem, where: s.id in ^system_ids), set: [hidden_at: nil])
    :ok
  end

  defp unhide_component(mask_id, system_ids) do
    system_ids
    |> Enum.reduce(MapSet.new(), fn id, acc ->
      MapSet.union(acc, reachable_system_ids(mask_id, id))
    end)
    |> MapSet.to_list()
    |> unhide_systems()
  end

  def add_system_to_map(%ChainMap{} = view, attrs, opts \\ []) do
    attrs = if Keyword.get(opts, :fill?, true), do: put_system_data(attrs), else: attrs
    solar_id = solar_system_id(attrs)
    unknown? = attrs[:unknown] == true or attrs["unknown"] in [true, "true"]

    case existing_system(view, solar_id, unknown?) do
      %MapSystem{} = system ->
        unhide_systems([system.id])
        ensure_view_position(view, system)
        {:ok, %{system | hidden_at: nil}}

      nil ->
        %MapSystem{mask_id: view.mask_id}
        |> MapSystem.changeset(attrs)
        |> Repo.insert()
        |> case do
          {:ok, system} = ok ->
            ensure_view_position(view, system)
            if jita?(system), do: ensure_welcome_notes(system)
            ok

          error ->
            error
        end
    end
  end

  defp existing_system(_view, nil, _unknown?), do: nil
  defp existing_system(_view, _solar_id, true), do: nil
  defp existing_system(_view, solar_id, _unknown?) when solar_id <= 0, do: nil

  defp existing_system(%ChainMap{} = view, solar_id, _unknown?) do
    Repo.get_by(MapSystem, mask_id: view.mask_id, solar_system_id: solar_id)
  end

  def first_map_for_mask(mask_id) do
    Repo.one(from(m in ChainMap, where: m.mask_id == ^mask_id, order_by: [asc: m.id], limit: 1))
  end

  defp jita?(%MapSystem{unknown: true}), do: false

  defp jita?(%MapSystem{} = system) do
    system.solar_system_id == @jita_solar_system_id or
      String.downcase(system.name || "") == "jita"
  end

  def add_unknown_system(%ChainMap{} = view, attrs \\ %{}) do
    add_system_to_map(
      view,
      Map.merge(%{unknown: true, solar_system_id: 0, name: "unknown"}, attrs)
    )
  end

  def ensure_unknown_nodes(%MapSystem{} = system) do
    view = first_map_for_mask(system.mask_id)

    signatures =
      system.id
      |> list_signatures()
      |> Enum.filter(&(&1.site_type == "wormhole"))

    keys =
      signatures
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.reject(&MapSet.member?(connection_codes(system), &1))

    untyped =
      signatures
      |> Enum.filter(&(SigParser.hole_code(&1.type_name) == nil))
      |> Enum.count(&(not untyped_paired?(system, &1)))

    existing = placeholder_connections(system)

    {created, taken} =
      Enum.reduce(keys, {0, MapSet.new()}, fn key, {created, taken} ->
        case ensure_typed_placeholder(system, view, existing, key, taken) do
          {:ok, nil, taken} -> {created, taken}
          {:ok, _conn, taken} -> {created + 1, taken}
          :error -> {created, taken}
        end
      end)

    placeholders =
      existing
      |> Enum.reject(fn {conn, _peer} -> MapSet.member?(taken, conn.id) end)
      |> Enum.filter(fn {conn, _peer} -> normalize_hole_type(conn.hole_type) == "" end)

    created + reconcile_untyped_placeholders(system, view, placeholders, untyped)
  end

  defp ensure_typed_placeholder(system, view, existing, key, taken) do
    case Enum.find(existing, &(normalize_hole_type(elem(&1, 0).hole_type) == key)) do
      {conn, _peer} ->
        {:ok, nil, MapSet.put(taken, conn.id)}

      nil ->
        case Enum.find(existing, fn {conn, _peer} ->
               normalize_hole_type(conn.hole_type) == "" and
                 not MapSet.member?(taken, conn.id)
             end) do
          {conn, _peer} ->
            case update_connection_hole_type(conn, key) do
              {:ok, _conn} -> {:ok, nil, MapSet.put(taken, conn.id)}
              {:error, _} -> :error
            end

          nil ->
            case add_unknown_placeholder(view, system, key) do
              {:ok, conn} -> {:ok, conn, MapSet.put(taken, conn.id)}
              :error -> :error
            end
        end
    end
  end

  defp reconcile_untyped_placeholders(system, view, placeholders, wanted) do
    excess = length(placeholders) - wanted

    cond do
      excess > 0 ->
        placeholders
        |> Enum.sort_by(fn {conn, _peer} -> conn.id end, :desc)
        |> Enum.take(excess)
        |> Enum.each(fn {conn, _peer} -> Repo.delete(conn) end)

        0

      excess < 0 ->
        Enum.reduce(1..-excess, 0, fn _, created ->
          case add_unknown_placeholder(view, system, nil) do
            {:ok, _conn} -> created + 1
            :error -> created
          end
        end)

      true ->
        0
    end
  end

  defp placeholder_connections(%MapSystem{} = system) do
    system.mask_id
    |> list_connections_with_endpoints()
    |> Enum.filter(fn {_conn, from, to} ->
      (from.id == system.id and to.unknown) or (to.id == system.id and from.unknown)
    end)
    |> Enum.map(fn {conn, from, to} -> {conn, if(from.id == system.id, do: to, else: from)} end)
  end

  defp connection_codes(%MapSystem{} = system) do
    system.mask_id
    |> list_connections_with_endpoints()
    |> Enum.filter(fn {_conn, from, to} -> from.id == system.id or to.id == system.id end)
    |> Enum.map(fn {conn, _from, _to} -> normalize_hole_type(conn.hole_type) end)
    |> MapSet.new()
  end

  defp untyped_paired?(%MapSystem{} = system, signature) do
    system.mask_id
    |> list_connections_with_endpoints()
    |> Enum.filter(fn {conn, from, to} ->
      (from.id == system.id or to.id == system.id) and not gate_connection?(conn) and
        normalize_hole_type(conn.hole_type) == ""
    end)
    |> Enum.map(fn {_conn, from, to} -> if from.id == system.id, do: to, else: from end)
    |> Enum.any?(fn peer ->
      peer.id
      |> list_signatures()
      |> Enum.any?(
        &(&1.site_type == "wormhole" and &1.sig_id == signature.sig_id and
            SigParser.hole_code(&1.type_name) == nil)
      )
    end)
  end

  defp add_unknown_placeholder(nil, _system, _hole_type), do: :error

  defp add_unknown_placeholder(%ChainMap{} = view, %MapSystem{} = system, hole_type) do
    case add_unknown_system(view) do
      {:ok, placeholder} ->
        case upsert_connection(system.mask_id, system.id, placeholder.id, %{
               hole_type: hole_type
             }) do
          {:ok, conn, _created?} -> {:ok, conn}
          _error -> :error
        end

      _error ->
        :error
    end
  end

  defp update_connection_hole_type(%MapConnection{} = conn, hole_type) do
    conn
    |> MapConnection.changeset(%{hole_type: hole_type})
    |> Repo.update()
  end

  def delete_unlinked_unknowns(mask_id) do
    Repo.delete_all(
      from(s in MapSystem,
        where:
          s.mask_id == ^mask_id and s.unknown and
            s.id not in ^connected_system_ids(mask_id)
      )
    )

    :ok
  end

  def reconcile_mask(mask_id) do
    pruned = drop_linked_placeholders(mask_id)
    :ok = delete_unlinked_unknowns(mask_id)
    reconcile_unknown_nodes(mask_id)
    :ok = delete_unlinked_unknowns(mask_id)
    _ = hide_detached_systems(mask_id)
    unhidden = unhide_reachable(mask_id)
    stale = prune_stale_detached_systems(mask_id)

    %{pruned: pruned, unhidden: unhidden, stale: stale}
  end

  def prune_stale_detached_systems(mask_id) do
    systems =
      Repo.all(
        from(s in MapSystem,
          where: s.mask_id == ^mask_id,
          select: %{id: s.id, solar_system_id: s.solar_system_id, detached: s.detached}
        )
      )

    home_solars =
      Repo.all(
        from(m in ChainMap,
          where: m.mask_id == ^mask_id and not is_nil(m.home_solar_system_id),
          select: m.home_solar_system_id
        )
      )
      |> MapSet.new()

    home_ids =
      for system <- systems, MapSet.member?(home_solars, system.solar_system_id), do: system.id

    occupied =
      mask_id
      |> Ztripwire.Tracking.list_occupants()
      |> MapSet.new(& &1.system_id)

    keep =
      connected_system_ids(mask_id)
      |> MapSet.new()
      |> MapSet.union(MapSet.new(content_system_ids(mask_id)))
      |> MapSet.union(occupied)
      |> MapSet.union(MapSet.new(home_ids))

    stale_ids =
      for system <- systems,
          system.detached,
          not MapSet.member?(keep, system.id),
          not MapSet.member?(home_solars, system.solar_system_id),
          do: system.id

    delete_stale_systems(stale_ids)
  end

  defp delete_stale_systems([]), do: 0

  defp delete_stale_systems(ids) do
    Repo.transaction(fn ->
      Repo.delete_all(from(p in MapViewSystem, where: p.map_system_id in ^ids))
      Repo.delete_all(from(s in Signature, where: s.map_system_id in ^ids))
      Repo.delete_all(from(c in Comment, where: c.map_system_id in ^ids))
      Repo.delete_all(from(f in Flare, where: f.map_system_id in ^ids))
      Repo.delete_all(from(s in SystemStat, where: s.map_system_id in ^ids))
      Repo.delete_all(from(s in MapSystem, where: s.id in ^ids))
    end)

    length(ids)
  end

  defp reconcile_unknown_nodes(mask_id) do
    mask_id
    |> signature_system_ids()
    |> Enum.map(&get_system/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.each(&ensure_unknown_nodes/1)
  end

  defp drop_linked_placeholders(mask_id) do
    connections = list_connections_with_endpoints(mask_id)

    real_codes =
      Enum.reduce(connections, %{}, fn {conn, from, to}, acc ->
        key = normalize_hole_type(conn.hole_type)

        if key == "" or from.unknown or to.unknown do
          acc
        else
          acc
          |> Map.update(from.id, MapSet.new([key]), &MapSet.put(&1, key))
          |> Map.update(to.id, MapSet.new([key]), &MapSet.put(&1, key))
        end
      end)

    connections
    |> Enum.filter(fn {conn, from, to} ->
      key = normalize_hole_type(conn.hole_type)
      system_id = known_placeholder_peer(from, to)

      key != "" and not is_nil(system_id) and
        MapSet.member?(Map.get(real_codes, system_id, MapSet.new()), key)
    end)
    |> tap(fn dropping -> Enum.each(dropping, fn {conn, _, _} -> Repo.delete(conn) end) end)
    |> length()
  end

  defp known_placeholder_peer(from, to) do
    cond do
      from.unknown and not to.unknown -> to.id
      to.unknown and not from.unknown -> from.id
      true -> nil
    end
  end

  defp unhide_reachable(mask_id) do
    ids =
      mask_id
      |> list_maps_for_mask()
      |> Enum.map(&home_system_id/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.reduce(MapSet.new(), fn home_id, acc ->
        MapSet.union(acc, reachable_system_ids(mask_id, home_id))
      end)
      |> MapSet.to_list()

    {count, _} =
      Repo.update_all(
        from(s in MapSystem, where: s.id in ^ids and not is_nil(s.hidden_at)),
        set: [hidden_at: nil]
      )

    count
  end

  def convert_unknown_system(%MapSystem{unknown: true} = system, attrs) do
    attrs = attrs |> fill_system_data() |> Map.put(:unknown, false)
    solar_id = solar_system_id(attrs)

    existing =
      if is_integer(solar_id) and solar_id > 0 do
        Repo.get_by(MapSystem, mask_id: system.mask_id, solar_system_id: solar_id)
      end

    if is_struct(existing, MapSystem) and existing.id != system.id do
      case merge_system(system, existing) do
        :ok ->
          broadcast_map_update(existing.mask_id)
          {:ok, existing}

        error ->
          error
      end
    else
      system
      |> MapSystem.changeset(attrs)
      |> Repo.update()
      |> case do
        {:ok, converted} = ok ->
          if jita?(converted), do: ensure_welcome_notes(converted)
          ok

        error ->
          error
      end
    end
  end

  defp merge_system(%MapSystem{} = source, %MapSystem{} = target) do
    case Repo.transaction(fn -> do_merge_system(source, target) end) do
      {:ok, _result} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp do_merge_system(source, target) do
    merge_signatures(source, target)
    merge_comments_and_flares(source, target)
    merge_stats(source, target)
    merge_connections(source, target)
    merge_positions(source, target)

    case delete_system(source) do
      {:ok, _deleted} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp merge_signatures(source, target) do
    Repo.all(from(s in Signature, where: s.map_system_id == ^source.id))
    |> Enum.each(fn signature ->
      case Repo.get_by(Signature, map_system_id: target.id, sig_id: signature.sig_id) do
        nil -> update_or_rollback(Ecto.Changeset.change(signature, map_system_id: target.id))
        _ -> delete_or_rollback(signature)
      end
    end)
  end

  defp merge_comments_and_flares(source, target) do
    Repo.update_all(
      from(c in Ztripwire.Mapping.Comment, where: c.map_system_id == ^source.id),
      set: [map_system_id: target.id]
    )

    Repo.update_all(
      from(f in Ztripwire.Mapping.Flare, where: f.map_system_id == ^source.id),
      set: [map_system_id: target.id]
    )
  end

  defp merge_stats(source, target) do
    case Repo.get_by(Ztripwire.Mapping.SystemStat, map_system_id: source.id) do
      nil ->
        :ok

      source_stat ->
        case Repo.get_by(Ztripwire.Mapping.SystemStat, map_system_id: target.id) do
          nil ->
            source_stat
            |> Ecto.Changeset.change(map_system_id: target.id)
            |> update_or_rollback()

          target_stat ->
            target_stat
            |> Ecto.Changeset.change(
              jumps: (target_stat.jumps || 0) + (source_stat.jumps || 0),
              kills: (target_stat.kills || 0) + (source_stat.kills || 0),
              visits: (target_stat.visits || 0) + (source_stat.visits || 0),
              recorded_at: max_datetime(target_stat.recorded_at, source_stat.recorded_at)
            )
            |> update_or_rollback()

            delete_or_rollback(source_stat)
        end
    end
  end

  defp max_datetime(nil, other), do: other
  defp max_datetime(other, nil), do: other
  defp max_datetime(a, b), do: if(NaiveDateTime.compare(a, b) == :lt, do: b, else: a)

  defp merge_connections(source, target) do
    Repo.all(
      from(c in MapConnection,
        where:
          c.mask_id == ^source.mask_id and
            (c.from_system_id == ^source.id or c.to_system_id == ^source.id)
      )
    )
    |> Enum.each(fn conn ->
      from_id = if conn.from_system_id == source.id, do: target.id, else: conn.from_system_id
      to_id = if conn.to_system_id == source.id, do: target.id, else: conn.to_system_id

      cond do
        from_id == to_id ->
          Repo.delete(conn)

        true ->
          existing =
            Repo.one(
              from(c in MapConnection,
                where:
                  c.mask_id == ^source.mask_id and c.id != ^conn.id and
                    ((c.from_system_id == ^from_id and c.to_system_id == ^to_id) or
                       (c.from_system_id == ^to_id and c.to_system_id == ^from_id))
              )
            )

          case existing do
            nil ->
              conn
              |> MapConnection.changeset(%{from_system_id: from_id, to_system_id: to_id})
              |> update_or_rollback()

            %MapConnection{} = survivor ->
              Repo.update_all(
                from(j in Ztripwire.Mapping.ConnectionJump,
                  where: j.map_connection_id == ^conn.id
                ),
                set: [map_connection_id: survivor.id]
              )

              delete_or_rollback(conn)
          end
      end
    end)
  end

  defp merge_positions(source, target) do
    Repo.all(from(p in MapViewSystem, where: p.map_system_id == ^source.id))
    |> Enum.each(fn position ->
      %MapViewSystem{}
      |> MapViewSystem.changeset(%{
        map_id: position.map_id,
        map_system_id: target.id,
        x: position.x,
        y: position.y
      })
      |> Repo.insert(Ztripwire.Repo.Upsert.conflict_options(:nothing, [:map_id, :map_system_id]))
      |> case do
        {:ok, inserted} -> inserted
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp update_or_rollback(changeset) do
    case Repo.update(changeset) do
      {:ok, row} -> row
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp delete_or_rollback(struct) do
    case Repo.delete(struct) do
      {:ok, row} -> row
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp fill_system_data(attrs), do: attrs |> drop_empty() |> put_system_data()

  defp drop_empty(attrs) do
    Map.reject(attrs, fn {_key, value} -> is_nil(value) or value == "" or value == [] end)
  end

  defp put_system_data(attrs) do
    name = attrs[:name] || attrs["name"]

    attrs
    |> solar_system_id()
    |> Systems.sde_attrs(name)
    |> Enum.reduce(attrs, fn {key, value}, acc ->
      if Map.has_key?(acc, key) or Map.has_key?(acc, to_string(key)) do
        acc
      else
        Map.put(acc, key, value)
      end
    end)
  end

  defp solar_system_id(attrs), do: attrs[:solar_system_id] || attrs["solar_system_id"]

  def update_system(%MapSystem{unknown: true} = system, attrs) do
    convert_unknown_system(system, attrs)
  end

  def update_system(%MapSystem{} = system, attrs) do
    attrs = if solar_changed?(system, attrs), do: fill_system_data(attrs), else: attrs

    system
    |> MapSystem.changeset(attrs)
    |> Repo.update()
  end

  defp solar_changed?(system, attrs) do
    solar = solar_system_id(attrs)
    is_integer(solar) and solar > 0 and solar != system.solar_system_id
  end

  def delete_system(%MapSystem{} = system) do
    Repo.delete_all(
      from(c in MapConnection,
        where: c.from_system_id == ^system.id or c.to_system_id == ^system.id
      )
    )

    Repo.delete(system)
  end

  def delete_map_full(%ChainMap{} = map) do
    result =
      Repo.transaction(fn ->
        if length(list_maps_for_mask(map.mask_id)) <= 1 do
          delete_mask_chain(map.mask_id)
        end

        case Repo.delete(map) do
          {:ok, deleted} -> deleted
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)

    case result do
      {:ok, deleted} -> {:ok, deleted}
      {:error, reason} -> {:error, reason}
    end
  end

  def delete_mask_chain(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    connection_ids =
      from(c in MapConnection, where: c.mask_id == ^mask_id, select: c.id)

    Repo.delete_all(
      from(j in Ztripwire.Mapping.ConnectionJump,
        where: j.map_connection_id in subquery(connection_ids)
      )
    )

    Repo.delete_all(from(s in Signature, where: s.map_system_id in subquery(system_ids)))

    Repo.delete_all(
      from(c in Ztripwire.Mapping.Comment, where: c.map_system_id in subquery(system_ids))
    )

    Repo.delete_all(
      from(f in Ztripwire.Mapping.Flare, where: f.map_system_id in subquery(system_ids))
    )

    Repo.delete_all(
      from(s in Ztripwire.Mapping.SystemStat, where: s.map_system_id in subquery(system_ids))
    )

    Repo.delete_all(from(c in MapConnection, where: c.mask_id == ^mask_id))
    Repo.delete_all(from(s in MapSystem, where: s.mask_id == ^mask_id))
    :ok
  end

  def get_connection!(id),
    do: Repo.get!(MapConnection, id) |> Repo.preload([:from_system, :to_system])

  def update_connection(%MapConnection{} = connection, attrs) do
    connection
    |> MapConnection.changeset(attrs)
    |> Repo.update()
  end

  def delete_connection(%MapConnection{} = connection), do: Repo.delete(connection)

  def sync_map_after_signature_change(%MapSystem{} = system, deleted_signatures)
      when is_list(deleted_signatures) do
    result =
      Repo.transaction(fn ->
        dropped = drop_connections_for_signatures(system, deleted_signatures)
        orphaned = drop_orphan_tripwire_connections(system)
        excluded = MapSet.union(dropped_pair_keys(dropped), dropped_pair_keys(orphaned))
        linked = auto_link_wormholes(system, excluded)

        _ = ensure_unknown_nodes(system)
        delete_unlinked_unknowns(system.mask_id)

        candidates =
          (dropped
           |> Enum.flat_map(fn {conn, _, _} -> [conn.from_system_id, conn.to_system_id] end)) ++
            (orphaned
             |> Enum.flat_map(fn {conn, _, _} -> [conn.from_system_id, conn.to_system_id] end)) ++
            (linked |> Enum.flat_map(fn conn -> [conn.from_system_id, conn.to_system_id] end))

        orphans = hide_orphan_systems(system.mask_id, Enum.uniq(candidates))
        hidden = orphans + hide_detached_systems(system.mask_id)
        _ = reconcile_mask(system.mask_id)

        {length(dropped) + length(orphaned), length(linked), hidden}
      end)

    case result do
      {:ok, counts} -> counts
      {:error, reason} -> transaction_failed("map_sync_failed", reason, {0, 0, 0})
    end
  end

  def drop_connections_for_signatures(%MapSystem{} = system, deleted_signatures) do
    connections = list_connections_with_endpoints(system.mask_id)
    keys = dropped_hole_keys(system, deleted_signatures)

    untyped =
      deleted_signatures
      |> Enum.count(&(&1.site_type == "wormhole" and SigParser.hole_code(&1.type_name) == nil))

    typed =
      Enum.filter(connections, fn {conn, from, to} ->
        (from.id == system.id or to.id == system.id) and
          MapSet.member?(keys, normalize_hole_type(conn.hole_type))
      end)

    untyped_drops =
      connections
      |> Enum.filter(fn {conn, from, to} -> untyped_placeholder?(conn, from, to, system.id) end)
      |> Enum.sort_by(fn {conn, _, _} -> conn.id end)
      |> Enum.take(untyped)

    (typed ++ untyped_drops)
    |> Enum.uniq_by(fn {conn, _, _} -> conn.id end)
    |> tap(fn dropping -> Enum.each(dropping, fn {conn, _, _} -> Repo.delete(conn) end) end)
  end

  defp dropped_hole_keys(%MapSystem{} = system, deleted_signatures) do
    deleted =
      deleted_signatures
      |> Enum.filter(&(&1.site_type == "wormhole"))
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    remaining =
      system.id
      |> list_signatures()
      |> Enum.filter(&(&1.site_type == "wormhole"))
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    MapSet.difference(deleted, remaining)
  end

  defp untyped_placeholder?(conn, from, to, system_id) do
    normalize_hole_type(conn.hole_type) == "" and
      ((from.id == system_id and to.unknown) or (to.id == system_id and from.unknown))
  end

  defp normalize_hole_type(nil), do: ""

  defp normalize_hole_type(value) do
    value |> to_string() |> String.trim() |> String.upcase()
  end

  defp drop_orphan_tripwire_connections(%MapSystem{} = system) do
    system.mask_id
    |> list_connections_with_endpoints()
    |> Enum.filter(fn {conn, from, to} ->
      conn.source == "tripwire" and
        (from.id == system.id or to.id == system.id) and
        not hole_backed?(conn, from, to)
    end)
    |> tap(fn dropping -> Enum.each(dropping, fn {conn, _, _} -> Repo.delete(conn) end) end)
  end

  defp hole_backed?(connection, from, to) do
    key = normalize_hole_type(connection.hole_type)

    Enum.any?([from, to], fn system ->
      system.id
      |> list_signatures()
      |> Enum.any?(&(&1.site_type == "wormhole" and signature_hole_key(&1) == key))
    end)
  end

  defp signature_hole_key(signature) do
    case SigParser.hole_code(signature.type_name) do
      nil -> ""
      code -> normalize_hole_type(code)
    end
  end

  def auto_link_wormholes(%MapSystem{} = system, excluded_pairs \\ MapSet.new()) do
    others =
      system.mask_id
      |> list_wormhole_signatures()
      |> Enum.reject(&(&1.map_system_id == system.id))

    connections = list_connections(system.mask_id)

    by_pair =
      Map.new(connections, &{Links.system_pair(&1.from_system_id, &1.to_system_id), &1})

    system.id
    |> list_signatures()
    |> Enum.filter(&(&1.site_type == "wormhole"))
    |> Enum.filter(&auto_link_candidate?(system, &1))
    |> Enum.flat_map(&link_targets(&1, others))
    |> Enum.uniq_by(& &1.map_system_id)
    |> Enum.reject(fn target ->
      MapSet.member?(
        excluded_pairs,
        pair_key(system.id, target.map_system_id, SigParser.wormhole_code(target.type_name))
      )
    end)
    |> Enum.filter(fn target ->
      case Map.get(by_pair, Links.system_pair(system.id, target.map_system_id)) do
        nil -> true
        conn -> conn.hole_type in [nil, ""]
      end
    end)
    |> Enum.flat_map(fn target -> link_wormhole(system, target, by_pair, connections) end)
  end

  defp link_wormhole(system, target, by_pair, connections) do
    code = SigParser.wormhole_code(target.type_name)

    cond do
      Map.has_key?(by_pair, Links.system_pair(system.id, target.map_system_id)) ->
        connect_wormhole(system, target, code)

      placeholder =
          find_placeholder(system.id, target.map_system_id, code, connections) ->
        case repoint_placeholder(placeholder, system, target) do
          {:ok, conn} -> [conn]
          {:error, _} -> []
        end

      true ->
        connect_wormhole(system, target, code)
    end
  end

  defp connect_wormhole(system, target, code) do
    case upsert_connection(system.mask_id, system.id, target.map_system_id, %{hole_type: code}) do
      {:ok, conn, _created?} -> [conn]
      {:error, _} -> []
    end
  end

  defp find_placeholder(system_id, target_id, code, connections) do
    placeholder_connection(system_id, code, connections) ||
      placeholder_connection(target_id, code, connections)
  end

  defp placeholder_connection(system_id, code, connections) when is_binary(code) do
    Enum.find(connections, fn conn ->
      conn.hole_type == code and
        (conn.from_system_id == system_id or conn.to_system_id == system_id) and
        placeholder_endpoint?(conn, system_id)
    end)
  end

  defp placeholder_connection(_system_id, _code, _connections), do: nil

  defp placeholder_endpoint?(conn, system_id) do
    peer_id =
      if conn.from_system_id == system_id, do: conn.to_system_id, else: conn.from_system_id

    case get_system(peer_id) do
      %MapSystem{unknown: true} -> true
      _ -> false
    end
  end

  defp repoint_placeholder(conn, system, target) do
    conn
    |> MapConnection.changeset(%{from_system_id: system.id, to_system_id: target.map_system_id})
    |> Repo.update()
  end

  defp dropped_pair_keys(dropped) do
    MapSet.new(dropped, fn {conn, _, _} ->
      pair_key(conn.from_system_id, conn.to_system_id, conn.hole_type)
    end)
  end

  defp pair_key(system_a_id, system_b_id, code) do
    Ztripwire.Mapping.Links.pair_key(system_a_id, system_b_id, code)
  end

  def hide_orphan_systems(mask_id, candidate_ids) do
    home_solars =
      Repo.all(
        from(m in ChainMap,
          where: m.mask_id == ^mask_id and not is_nil(m.home_solar_system_id),
          select: m.home_solar_system_id
        )
      )

    query =
      from(s in MapSystem,
        where:
          s.mask_id == ^mask_id and is_nil(s.hidden_at) and s.detached == false and
            s.id in ^candidate_ids and
            s.id not in ^connected_system_ids(mask_id)
      )

    query =
      if home_solars == [] do
        query
      else
        from(s in query, where: s.solar_system_id not in ^home_solars)
      end

    {count, _} =
      Repo.update_all(query, set: [hidden_at: DateTime.utc_now() |> DateTime.truncate(:second)])

    count
  end

  defp connected_system_ids(mask_id) do
    from_ids =
      from(c in MapConnection, where: c.mask_id == ^mask_id, select: c.from_system_id)

    to_ids =
      from(c in MapConnection, where: c.mask_id == ^mask_id, select: c.to_system_id)

    from_ids
    |> union_all(^to_ids)
    |> Repo.all()
    |> MapSet.new()
    |> MapSet.to_list()
  end

  def hide_detached_systems(mask_id) do
    homes =
      mask_id
      |> list_maps_for_mask()
      |> Enum.map(&home_system_id/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    if homes == [] do
      0
    else
      reachable =
        Enum.reduce(homes, MapSet.new(), fn home_id, acc ->
          MapSet.union(acc, reachable_system_ids(mask_id, home_id))
        end)

      {count, _} =
        Repo.update_all(
          from(s in MapSystem,
            where:
              s.mask_id == ^mask_id and is_nil(s.hidden_at) and s.detached == false and
                s.id not in ^MapSet.to_list(reachable)
          ),
          set: [hidden_at: DateTime.utc_now() |> DateTime.truncate(:second)]
        )

      count
    end
  end

  defp home_system_id(%ChainMap{home_solar_system_id: nil}), do: nil

  defp home_system_id(%ChainMap{home_solar_system_id: solar, mask_id: mask_id}) do
    case Repo.one(
           from(s in MapSystem, where: s.mask_id == ^mask_id and s.solar_system_id == ^solar)
         ) do
      %MapSystem{id: id} -> id
      nil -> nil
    end
  end

  defp reachable_system_ids(mask_id, home_id) do
    adj =
      Repo.all(
        from(c in MapConnection,
          where: c.mask_id == ^mask_id,
          select: {c.from_system_id, c.to_system_id}
        )
      )
      |> Enum.reduce(%{}, fn {from_id, to_id}, acc ->
        acc
        |> Map.update(from_id, [to_id], &[to_id | &1])
        |> Map.update(to_id, [from_id], &[from_id | &1])
      end)

    Layout.bfs_reachable(:queue.from_list([home_id]), adj, MapSet.new([home_id]))
  end

  def cycle_connection_ids(connections, root_id \\ nil),
    do: Layout.cycle_connection_ids(connections, root_id)

  defdelegate drawn_connections(connections), to: Ztripwire.Mapping.Layout

  defp auto_link_candidate?(system, signature) do
    case SigParser.wormhole_code(signature.type_name) do
      nil ->
        true

      code ->
        case connection_for_code(system, code) do
          nil -> true
          connection -> placeholder_endpoint?(connection, system.id)
        end
    end
  end

  defp link_targets(signature, others) do
    Ztripwire.Mapping.Links.link_targets(signature, others)
  end

  def prune_expired_signatures(now \\ DateTime.utc_now()) do
    expired_query =
      from(s in Signature,
        where:
          (is_nil(s.site_type) or s.site_type != "gate") and not is_nil(s.expires_at) and
            s.expires_at < ^now
      )

    expired = Repo.all(expired_query)
    {count, _} = Repo.delete_all(expired_query)

    expired
    |> Enum.filter(&(&1.site_type == "wormhole"))
    |> Enum.group_by(& &1.map_system_id)
    |> Enum.each(fn {system_id, signatures} ->
      system = get_system!(system_id)
      dropped = drop_connections_for_signatures(system, signatures)

      candidates =
        dropped
        |> Enum.flat_map(fn {conn, _, _} -> [conn.from_system_id, conn.to_system_id] end)
        |> Enum.uniq()

      hide_orphan_systems(system.mask_id, candidates)
      hide_detached_systems(system.mask_id)
      delete_unlinked_unknowns(system.mask_id)
      prune_stale_detached_systems(system.mask_id)
      broadcast_map_update(system.mask_id)
    end)

    {:ok, count}
  end

  defp broadcast_map_update(mask_id) do
    Phoenix.PubSub.broadcast(
      Ztripwire.PubSub,
      Ztripwire.Tracking.mask_topic(mask_id),
      {:map_updated, mask_id}
    )
  end

  def list_signatures(system_id) do
    Repo.all(
      from(s in Signature,
        where: s.map_system_id == ^system_id,
        order_by: [asc: s.sig_id]
      )
    )
  end

  def signature_system_ids(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    Repo.all(
      from(sig in Signature,
        where: sig.map_system_id in subquery(system_ids),
        select: sig.map_system_id,
        distinct: true
      )
    )
  end

  def content_system_ids(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    signature_ids =
      Repo.all(
        from(sig in Signature,
          where: sig.map_system_id in subquery(system_ids),
          select: sig.map_system_id,
          distinct: true
        )
      )

    comment_ids =
      Repo.all(
        from(c in Comment,
          where: c.map_system_id in subquery(system_ids) and c.body != ^@welcome_shortcuts,
          select: c.map_system_id,
          distinct: true
        )
      )

    flare_ids =
      Repo.all(
        from(f in Flare,
          where: f.map_system_id in subquery(system_ids),
          select: f.map_system_id,
          distinct: true
        )
      )

    favorite_ids =
      Repo.all(
        from(s in MapSystem,
          where: s.mask_id == ^mask_id and s.favorite,
          select: s.id
        )
      )

    Enum.uniq(signature_ids ++ comment_ids ++ flare_ids ++ favorite_ids)
  end

  def upsert_signatures(%MapSystem{} = system, entries, %Character{id: character_id})
      when is_list(entries) do
    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)

    result =
      Repo.transaction(fn ->
        {added, updated, counts} =
          Enum.reduce(entries, {0, 0, %{}}, fn entry, acc ->
            upsert_signature(system, entry, character_id, now, acc)
          end)

        Accounts.bump_stats(character_id, Map.to_list(counts))
        {added, updated}
      end)

    case result do
      {:ok, counts} -> counts
      {:error, reason} -> transaction_failed("signature_paste_failed", reason)
    end
  end

  defp upsert_signature(system, entry, character_id, now, {added, updated, counts}) do
    existing = Repo.get_by(Signature, map_system_id: system.id, sig_id: entry.sig_id)

    case existing do
      %Signature{site_type: "gate"} ->
        {added, updated, counts}

      nil ->
        attrs =
          entry
          |> SigParser.scan_insert_attrs(now)
          |> Map.merge(%{
            map_system_id: system.id,
            created_by_id: character_id,
            updated_by_id: character_id
          })

        case %Signature{} |> Signature.changeset(attrs) |> Repo.insert() do
          {:ok, signature} ->
            {added + 1, updated,
             bump_counts(
               counts,
               :signatures_added,
               :wormholes_added,
               signature.site_type == "wormhole"
             )}

          {:error, reason} ->
            log_signature_paste_row_failure(system, entry, :insert, reason)
            {added, updated, counts}
        end

      %Signature{} = signature ->
        case SigParser.scan_update_attrs(signature, entry, now) do
          :skip ->
            {added, updated, counts}

          attrs ->
            attrs = Map.put(attrs, :updated_by_id, character_id)

            case signature |> Signature.changeset(attrs) |> Repo.update() do
              {:ok, updated_signature} ->
                {added, updated + 1,
                 bump_counts(
                   counts,
                   :signatures_updated,
                   :wormholes_updated,
                   updated_signature.site_type == "wormhole"
                 )}

              {:error, reason} ->
                log_signature_paste_row_failure(system, entry, :update, reason)
                {added, updated, counts}
            end
        end
    end
  end

  defp log_signature_paste_row_failure(system, entry, action, reason) do
    Ztripwire.Log.error(%{
      event: "signature_paste_row_failed",
      mask_id: system.mask_id,
      map_system_id: system.id,
      sig_id: Map.get(entry, :sig_id),
      action: action,
      outcome: "error",
      error: Ztripwire.Log.error_from(reason)
    })
  end

  def ensure_wormhole_signature(%MapSystem{} = target, request, character) do
    signatures = list_signatures(target.id)

    case WormholeSignatures.counterpart(target, signatures, request, character_id(character)) do
      {:existing, signature} ->
        {:ok, signature}

      {:create, attrs} ->
        %Signature{}
        |> Signature.changeset(attrs)
        |> Repo.insert()
    end
  end

  defp character_id(%Character{id: id}), do: id
  defp character_id(_character), do: nil

  def create_signature(%MapSystem{} = system, attrs, %Character{id: character_id}) do
    attrs = with_expires_at(attrs)

    case %Signature{}
         |> Signature.changeset(
           merge_attrs(attrs, %{
             map_system_id: system.id,
             created_by_id: character_id,
             updated_by_id: character_id
           })
         )
         |> Repo.insert() do
      {:ok, signature} = ok ->
        Accounts.bump_stats(character_id, signature_added_stats(signature.site_type))
        ok

      error ->
        error
    end
  end

  def update_signature(%Signature{} = signature, attrs, %Character{id: character_id}) do
    attrs = with_expires_at(attrs, signature)

    case signature
         |> Signature.changeset(merge_attrs(attrs, %{updated_by_id: character_id}))
         |> Repo.update() do
      {:ok, updated} = ok ->
        Accounts.bump_stats(character_id, signature_updated_stats(updated.site_type))
        ok

      error ->
        error
    end
  end

  defp with_expires_at(attrs, existing \\ nil) do
    life_length =
      attrs[:life_length] || attrs["life_length"] || (existing && existing.life_length) || 259_200

    life_length =
      if is_binary(life_length),
        do:
          (case Integer.parse(life_length) do
             {n, ""} -> n
             _ -> 259_200
           end),
        else: life_length

    scanned_at =
      attrs[:inserted_at] || attrs["inserted_at"] || (existing && existing.inserted_at) ||
        DateTime.utc_now() |> DateTime.to_naive() |> NaiveDateTime.truncate(:second)

    site_type = attrs[:site_type] || attrs["site_type"] || (existing && existing.site_type)

    expires_at =
      if site_type == "gate" do
        nil
      else
        attrs[:expires_at] || attrs["expires_at"] ||
          NaiveDateTime.add(scanned_at, life_length, :second)
      end

    attrs |> Map.put(:life_length, life_length) |> Map.put(:expires_at, expires_at)
  end

  def delete_signature(%Signature{} = signature, character \\ nil) do
    result =
      Repo.transaction(fn ->
        drop_gate_connection(signature)

        signature
        |> paired_signatures()
        |> Enum.each(&delete_signature_row(&1, character))

        case delete_signature_row(signature, character) do
          {:ok, deleted} -> deleted
          {:error, changeset} -> Repo.rollback(changeset)
        end
      end)

    case result do
      {:ok, deleted} -> {:ok, deleted}
      {:error, reason} -> {:error, reason}
    end
  end

  defp delete_signature_row(signature, character) do
    result = Repo.delete(signature)

    if match?({:ok, _}, result) and is_struct(character, Character) do
      Accounts.bump_stats(character.id, signature_deleted_stats(signature.site_type))
    end

    result
  end

  defp drop_gate_connection(%Signature{site_type: "gate", type_name: name} = signature)
       when is_binary(name) and name != "" do
    with %MapSystem{} = system <- get_system(signature.map_system_id),
         %MapConnection{} = connection <- gate_connection_for(system, name) do
      Repo.delete(connection)
    else
      _ -> :ok
    end
  end

  defp drop_gate_connection(_signature), do: :ok

  defp gate_connection_for(%MapSystem{} = system, name) do
    system.mask_id
    |> list_connections_with_endpoints()
    |> Enum.find_value(fn {connection, from, to} ->
      if gate_connection?(connection) and
           ((from.id == system.id and same_system_name?(to.name, name)) or
              (to.id == system.id and same_system_name?(from.name, name))),
         do: connection
    end)
  end

  defp same_system_name?(name, other) do
    is_binary(name) and is_binary(other) and String.downcase(name) == String.downcase(other)
  end

  defp paired_signatures(%Signature{site_type: "wormhole"} = signature) do
    with code when not is_nil(code) <- SigParser.wormhole_code(signature.type_name),
         %MapSystem{} = system <- get_system(signature.map_system_id),
         %MapConnection{} = connection <- connection_for_code(system, code) do
      peer_id =
        if connection.from_system_id == system.id,
          do: connection.to_system_id,
          else: connection.from_system_id

      peer_id
      |> list_signatures()
      |> Enum.filter(
        &(&1.site_type == "wormhole" and SigParser.wormhole_code(&1.type_name) == code)
      )
    else
      _ -> []
    end
  end

  defp paired_signatures(_signature), do: []

  defp connection_for_code(system, code) do
    system.mask_id
    |> list_connections()
    |> Enum.find(
      &(&1.hole_type == code and
          (&1.from_system_id == system.id or &1.to_system_id == system.id))
    )
  end

  defp signature_added_stats("wormhole"), do: [signatures_added: 1, wormholes_added: 1]
  defp signature_added_stats(_), do: [signatures_added: 1]

  defp signature_updated_stats("wormhole"), do: [signatures_updated: 1, wormholes_updated: 1]
  defp signature_updated_stats(_), do: [signatures_updated: 1]

  defp signature_deleted_stats("wormhole"), do: [signatures_deleted: 1, wormholes_deleted: 1]
  defp signature_deleted_stats(_), do: [signatures_deleted: 1]

  defp bump_counts(counts, key, _wormhole_key, false) do
    Map.update(counts, key, 1, &(&1 + 1))
  end

  defp bump_counts(counts, key, wormhole_key, true) do
    counts
    |> Map.update(key, 1, &(&1 + 1))
    |> Map.update(wormhole_key, 1, &(&1 + 1))
  end

  def get_signature!(id), do: Repo.get!(Signature, id)

  def get_signature(id), do: Repo.get(Signature, id)

  def clear_escout_links(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    Repo.delete_all(
      from(c in MapConnection,
        where: c.mask_id == ^mask_id and c.source == "eve-scout"
      )
    )

    Repo.delete_all(
      from(s in Signature,
        where: s.map_system_id in subquery(system_ids) and s.source == "eve-scout"
      )
    )

    :ok
  end

  def list_wormhole_signatures(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    Repo.all(
      from(sig in Signature,
        where: sig.map_system_id in subquery(system_ids) and sig.site_type == "wormhole",
        order_by: [asc: sig.sig_id]
      )
    )
  end

  def sync_connection_life(%MapConnection{} = connection) do
    with code when is_binary(code) and code != "" <- connection.hole_type,
         :update <- time_status_action(connection.time_status) do
      connection
      |> matching_wormhole_signatures(code)
      |> Enum.each(fn signature -> apply_time_status(signature, connection.time_status) end)
    else
      _ -> :ok
    end

    :ok
  end

  defp time_status_action("<1h"), do: :update
  defp time_status_action("critical"), do: :update
  defp time_status_action("stable"), do: :update
  defp time_status_action(_), do: :noop

  defp apply_time_status(%Signature{} = signature, time_status) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    expires_at =
      case time_status do
        "critical" -> DateTime.add(now, 4 * 3600, :second)
        "<1h" -> DateTime.add(now, 3600, :second)
        _stable -> DateTime.add(signature.inserted_at, signature.life_length || 259_200, :second)
      end

    signature
    |> Signature.changeset(%{expires_at: expires_at})
    |> Repo.update()
  end

  defp matching_wormhole_signatures(%MapConnection{} = connection, code) do
    ids = [connection.from_system_id, connection.to_system_id]

    Repo.all(
      from(s in Signature,
        where: s.map_system_id in ^ids and s.site_type == "wormhole"
      )
    )
    |> Enum.filter(&(Ztripwire.Signatures.wormhole_code(&1.type_name) == code))
  end

  def sync_signature_to_connections(%ChainMap{} = map, %MapSystem{} = system, old_code, new_code)
      when is_binary(new_code) do
    map.mask_id
    |> list_connections_with_endpoints()
    |> Enum.filter(fn {conn, from, to} ->
      (from.id == system.id or to.id == system.id) and
        (conn.hole_type in [nil, ""] or (not is_nil(old_code) and conn.hole_type == old_code))
    end)
    |> Enum.each(fn {conn, _, _} -> update_connection(conn, %{hole_type: new_code}) end)

    :ok
  end

  def sync_signature_to_connections(_map, _system, _old_code, _new_code), do: :ok

  def list_comments(system_id) do
    Repo.all(
      from(c in Ztripwire.Mapping.Comment,
        where: c.map_system_id == ^system_id,
        order_by: [desc: c.sticky, asc: c.id],
        preload: [:character, :updated_by]
      )
    )
  end

  def welcome_notes, do: [@welcome_shortcuts]

  def ensure_welcome_notes(%MapSystem{} = system) do
    mask_id = system.mask_id
    existing = system.id |> list_comments() |> Enum.map(& &1.body)

    welcome_notes()
    |> Enum.reject(&(&1 in existing))
    |> Enum.each(fn body ->
      {:ok, _} = create_comment(system, %{body: body, mask_id: mask_id})
    end)

    :ok
  end

  def refresh_welcome_shortcuts do
    from(c in Ztripwire.Mapping.Comment, where: like(c.body, "# Shortcuts%"))
    |> Repo.all()
    |> Enum.reject(&(&1.body == @welcome_shortcuts))
    |> Enum.each(fn comment ->
      {:ok, _} =
        comment
        |> Ztripwire.Mapping.Comment.changeset(%{body: @welcome_shortcuts})
        |> Repo.update()
    end)

    :ok
  end

  def seed_welcome_notes do
    from(s in MapSystem,
      where: not s.unknown and (s.solar_system_id == ^@jita_solar_system_id or s.name == "Jita")
    )
    |> Repo.all()
    |> Enum.each(&ensure_welcome_notes/1)
  end

  def create_comment(%MapSystem{} = system, attrs, character \\ nil) do
    character_id = if is_struct(character, Character), do: character.id, else: nil

    case %Ztripwire.Mapping.Comment{}
         |> Ztripwire.Mapping.Comment.changeset(
           merge_attrs(attrs, %{
             map_system_id: system.id,
             mask_id: system.mask_id,
             character_id: character_id,
             updated_by_id: character_id
           })
         )
         |> Repo.insert() do
      {:ok, _} = ok ->
        if is_struct(character, Character) do
          Accounts.bump_stats(character.id, comments_added: 1)
        end

        ok

      error ->
        error
    end
  end

  def delete_comment(%Ztripwire.Mapping.Comment{} = comment, character \\ nil) do
    case Repo.delete(comment) do
      {:ok, _} = ok ->
        if is_struct(character, Character) do
          Accounts.bump_stats(character.id, comments_deleted: 1)
        end

        ok

      error ->
        error
    end
  end

  def get_comment!(id), do: Repo.get!(Ztripwire.Mapping.Comment, id)

  def get_comment(id), do: Repo.get(Ztripwire.Mapping.Comment, id)

  def update_comment(%Ztripwire.Mapping.Comment{} = comment, attrs, character \\ nil) do
    attrs =
      attrs
      |> then(fn attrs ->
        if is_struct(character, Character),
          do: Map.put(attrs, :updated_by_id, character.id),
          else: attrs
      end)
      |> then(fn attrs ->
        if Map.has_key?(attrs, :body) or Map.has_key?(attrs, "body"),
          do: Map.put(attrs, :edited, true),
          else: attrs
      end)

    case comment
         |> Ztripwire.Mapping.Comment.changeset(attrs)
         |> Repo.update() do
      {:ok, _} = ok ->
        if is_struct(character, Character) do
          Accounts.bump_stats(character.id, comments_updated: 1)
        end

        ok

      error ->
        error
    end
  end

  def move_comment(%Ztripwire.Mapping.Comment{} = comment, to_system_id, character \\ nil) do
    case comment
         |> Ztripwire.Mapping.Comment.changeset(%{map_system_id: to_system_id})
         |> Repo.update() do
      {:ok, _} = ok ->
        if is_struct(character, Character) do
          Accounts.bump_stats(character.id, comments_updated: 1)
        end

        ok

      error ->
        error
    end
  end

  def prune_expired_flares(now \\ DateTime.utc_now()) do
    {count, _} =
      Repo.delete_all(
        from(f in Ztripwire.Mapping.Flare,
          where: not is_nil(f.expires_at) and f.expires_at < ^now
        )
      )

    {:ok, count}
  end

  def upsert_system_stat(%MapSystem{} = system, attrs) do
    case Repo.get_by(Ztripwire.Mapping.SystemStat, map_system_id: system.id) do
      nil ->
        %Ztripwire.Mapping.SystemStat{}
        |> Ztripwire.Mapping.SystemStat.changeset(Map.put(attrs, :map_system_id, system.id))
        |> Repo.insert()

      %Ztripwire.Mapping.SystemStat{} = stat ->
        stat
        |> Ztripwire.Mapping.SystemStat.changeset(attrs)
        |> Repo.update()
    end
  end

  def get_system_stat(system_id),
    do: Repo.get_by(Ztripwire.Mapping.SystemStat, map_system_id: system_id)

  def map_solar_ids do
    Repo.all(
      from(s in MapSystem,
        where: not is_nil(s.solar_system_id),
        select: s.solar_system_id,
        distinct: true
      )
    )
  end

  def record_system_activity(attrs) do
    %SystemActivity{}
    |> SystemActivity.changeset(attrs)
    |> Repo.insert(on_conflict: :nothing)
  end

  def list_system_activity(solar_system_id, since) do
    Repo.all(
      from(a in SystemActivity,
        where: a.solar_system_id == ^solar_system_id and a.recorded_at >= ^since,
        order_by: [asc: a.recorded_at]
      )
    )
  end

  def prune_system_activity(before) do
    Repo.delete_all(from(a in SystemActivity, where: a.recorded_at < ^before))
  end

  def bucket_activity(rows, now, count, width_hours) do
    width_s = width_hours * 3600
    empty = List.duplicate(0, count)
    now = naive(now)

    {jumps, ships, pods, npcs} =
      Enum.reduce(rows, {empty, empty, empty, empty}, fn row, {jumps, ships, pods, npcs} ->
        age_s = NaiveDateTime.diff(now, naive(row.recorded_at))
        index = count - 1 - div(max(age_s, 0), width_s)

        if index >= 0 and index < count do
          {
            List.update_at(jumps, index, &(&1 + (row.ship_jumps || 0))),
            List.update_at(ships, index, &(&1 + (row.ship_kills || 0))),
            List.update_at(pods, index, &(&1 + (row.pod_kills || 0))),
            List.update_at(npcs, index, &(&1 + (row.npc_kills || 0)))
          }
        else
          {jumps, ships, pods, npcs}
        end
      end)

    {jumps, ships, pods, npcs}
  end

  defp naive(%NaiveDateTime{} = value), do: value
  defp naive(%DateTime{} = value), do: DateTime.to_naive(value)

  def list_system_stats(mask_id) do
    system_ids = from(s in MapSystem, where: s.mask_id == ^mask_id, select: s.id)

    Repo.all(
      from(st in Ztripwire.Mapping.SystemStat, where: st.map_system_id in subquery(system_ids))
    )
    |> Map.new(&{&1.map_system_id, &1})
  end

  def record_visit(%MapSystem{} = system) do
    case get_system_stat(system.id) do
      nil ->
        upsert_system_stat(system, %{
          visits: 1,
          recorded_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })

      stat ->
        upsert_system_stat(system, %{
          visits: (stat.visits || 0) + 1,
          recorded_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })
    end
  end

  def character_statistics(nil) do
    %{
      signatures_added: 0,
      signatures_updated: 0,
      signatures_deleted: 0,
      wormholes_added: 0,
      wormholes_updated: 0,
      wormholes_deleted: 0,
      comments_added: 0,
      comments_updated: 0,
      comments_deleted: 0,
      systems_visited: 0,
      logins: 0,
      last_login: nil
    }
  end

  def character_statistics(%{id: id}) do
    case Repo.get(Character, id) do
      nil ->
        character_statistics(nil)

      character ->
        %{
          signatures_added: character.signatures_added || 0,
          signatures_updated: character.signatures_updated || 0,
          signatures_deleted: character.signatures_deleted || 0,
          wormholes_added: character.wormholes_added || 0,
          wormholes_updated: character.wormholes_updated || 0,
          wormholes_deleted: character.wormholes_deleted || 0,
          comments_added: character.comments_added || 0,
          comments_updated: character.comments_updated || 0,
          comments_deleted: character.comments_deleted || 0,
          systems_visited: character.systems_visited || 0,
          logins: character.login_count || 0,
          last_login: character.last_login_at
        }
    end
  end

  def account_statistics(nil), do: character_statistics(nil)

  def account_statistics(%{id: id}) do
    case Repo.get(Character, id) do
      nil ->
        character_statistics(nil)

      character ->
        case Accounts.list_account_characters(character) do
          [] -> character_statistics(nil)
          characters -> aggregate_statistics(characters)
        end
    end
  end

  defp aggregate_statistics(characters) do
    %{
      signatures_added: sum_stat(characters, :signatures_added),
      signatures_updated: sum_stat(characters, :signatures_updated),
      signatures_deleted: sum_stat(characters, :signatures_deleted),
      wormholes_added: sum_stat(characters, :wormholes_added),
      wormholes_updated: sum_stat(characters, :wormholes_updated),
      wormholes_deleted: sum_stat(characters, :wormholes_deleted),
      comments_added: sum_stat(characters, :comments_added),
      comments_updated: sum_stat(characters, :comments_updated),
      comments_deleted: sum_stat(characters, :comments_deleted),
      systems_visited: sum_stat(characters, :systems_visited),
      logins: sum_stat(characters, :login_count),
      last_login: latest_login(characters)
    }
  end

  defp sum_stat(characters, field) do
    Enum.reduce(characters, 0, fn character, total ->
      total + (Map.get(character, field) || 0)
    end)
  end

  defp latest_login(characters) do
    characters
    |> Enum.map(& &1.last_login_at)
    |> Enum.reject(&is_nil/1)
    |> Enum.max(DateTime, fn -> nil end)
  end

  defp transaction_failed(event, reason, fallback \\ {0, 0}) do
    Ztripwire.Log.error(%{event: event, error: Ztripwire.Log.error_from(reason)})
    fallback
  end

  defp merge_attrs(attrs, extra), do: Map.merge(attrs, extra)
end
