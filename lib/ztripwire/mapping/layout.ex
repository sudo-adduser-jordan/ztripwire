defmodule Ztripwire.Mapping.Layout do
  @pan_pad 40
  @node_w 156.0
  @node_h 88.0
  @view_w 1000.0
  @view_h 700.0
  @default_zoom 0.512

  def node_size, do: {@node_w, @node_h}

  def default_zoom, do: @default_zoom

  def zoom_for_scale(scale) when is_number(scale) do
    scale = scale |> min(200) |> max(50)
    @default_zoom * scale / 100
  end

  def zoom_for_scale(_), do: @default_zoom

  def view_size(zoom \\ @default_zoom), do: {@view_w / zoom, @view_h / zoom}

  def clamp_pan(systems, x, y, zoom \\ @default_zoom) do
    {view_w, view_h} = view_size(zoom)

    case system_bounds(systems) do
      nil ->
        {x, y}

      {min_x, min_y, max_x, max_y} ->
        {clamp_axis(x, min_x, max_x, view_w, :center),
         clamp_axis(y, min_y, max_y, view_h, :start)}
    end
  end

  def home_center(systems, map, zoom \\ @default_zoom) do
    with solar when is_integer(solar) <- map && map.home_solar_system_id,
         home when not is_nil(home) <- Enum.find(systems, &(&1.solar_system_id == solar)) do
      {view_w, _view_h} = view_size(zoom)
      {home.x + @node_w / 2 - view_w / 2, top_pan(systems)}
    else
      _ -> clamp_pan(systems, 0, 0, zoom)
    end
  end

  def tree_layout(systems, connections, orientation \\ "down", spacing \\ 1.0, opts \\ []) do
    ids = Enum.map(systems, & &1.id)

    if ids == [] do
      %{}
    else
      adj = undirected_adj(ids, connections)
      roots = tree_roots(ids, connections, opts)
      {parent, children, depths, roots} = spanning_tree(adj, roots, ids)
      _ = parent
      x_index = assign_x_index(roots, children)

      leaf_count =
        case Map.values(x_index) do
          [] -> 1
          values -> values |> Enum.max() |> Kernel.+(1)
        end

      mid = (leaf_count - 1) / 2

      Map.new(ids, fn id ->
        xi = Map.get(x_index, id, mid)
        depth = Map.get(depths, id, 0)
        {x, y} = orient_tidy_position(orientation, depth, xi, mid, spacing)
        {id, %{x: x, y: y}}
      end)
    end
  end

  @spec tree_parents([term()], [term()], keyword()) :: map()
  def tree_parents(systems, connections, opts \\ []) do
    ids = Enum.map(systems, & &1.id)

    if ids == [] do
      %{}
    else
      adj = undirected_adj(ids, connections)
      roots = tree_roots(ids, connections, opts)
      {parent, _children, _depths, _roots} = spanning_tree(adj, roots, ids)
      parent
    end
  end

  @spec collapse_hidden_ids([term()], [term()], term(), keyword()) :: MapSet.t()
  def collapse_hidden_ids(systems, connections, collapsed_ids, opts \\ []) do
    ids = Enum.map(systems, & &1.id)

    if ids == [] do
      MapSet.new()
    else
      adj = undirected_adj(ids, connections)
      roots = layout_roots(ids, connections, opts)

      collapsed =
        MapSet.intersection(MapSet.new(collapsed_ids), MapSet.new(ids))

      {_parent, children, _depths, _roots} = spanning_tree(adj, roots, ids)

      Enum.reduce(collapsed, %{}, fn id, hidden ->
        Map.merge(hidden, descendant_flags(children, id))
      end)
      |> Map.keys()
      |> MapSet.new()
    end
  end

  def collapse_hidden_counts(systems, connections, collapsed_ids, opts \\ []) do
    collapsed =
      MapSet.intersection(
        MapSet.new(collapsed_ids),
        MapSet.new(systems, & &1.id)
      )

    hidden = collapse_hidden_ids(systems, connections, collapsed, opts)

    Map.new(collapsed, fn id ->
      revealed =
        collapse_hidden_ids(systems, connections, MapSet.delete(collapsed, id), opts)

      {id, MapSet.size(MapSet.difference(hidden, revealed))}
    end)
  end

  def chain_home_id(systems, %{home_solar_system_id: solar}) when is_integer(solar) do
    case Enum.find(systems, &(&1.solar_system_id == solar)) do
      %{id: id} -> id
      nil -> nil
    end
  end

  def chain_home_id(_systems, _map), do: nil

  def cycle_connection_ids(connections, _root_id \\ nil) do
    connections
    |> Enum.sort_by(fn {conn, _from, _to} -> conn.id end)
    |> Enum.reduce({%{}, MapSet.new()}, fn {conn, from, to}, {parents, cycle} ->
      parents =
        parents
        |> Map.put_new(from.id, from.id)
        |> Map.put_new(to.id, to.id)

      if from.id == to.id or root_of(parents, from.id) == root_of(parents, to.id) do
        {parents, MapSet.put(cycle, conn.id)}
      else
        {union(parents, from.id, to.id), cycle}
      end
    end)
    |> elem(1)
  end

  def drawn_connections(connections) do
    cycle = cycle_connection_ids(connections)

    Enum.reject(connections, fn {conn, _from, _to} ->
      MapSet.member?(cycle, conn.id)
    end)
  end

  def bfs_reachable(queue, adj, seen) do
    case :queue.out(queue) do
      {:empty, _} ->
        seen

      {{:value, id}, rest} ->
        {queue, seen} =
          Enum.reduce(Map.get(adj, id, []), {rest, seen}, fn neighbor, {q, s} ->
            if MapSet.member?(s, neighbor) do
              {q, s}
            else
              {:queue.in(neighbor, q), MapSet.put(s, neighbor)}
            end
          end)

        bfs_reachable(queue, adj, seen)
    end
  end

  defp top_pan([]), do: 0

  defp top_pan(systems) do
    systems |> Enum.map(&(&1.y - @pan_pad)) |> Enum.min()
  end

  defp system_bounds([]), do: nil

  defp system_bounds(systems) do
    Enum.reduce(systems, nil, fn system, acc ->
      {min_x, min_y, max_x, max_y} = acc || {system.x, system.y, system.x, system.y}

      {min(min_x, system.x), min(min_y, system.y), max(max_x, system.x + @node_w),
       max(max_y, system.y + @node_h)}
    end)
  end

  defp clamp_axis(value, first, last, size, align) do
    low = first - @pan_pad
    high = last + @pan_pad - size

    if low <= high do
      value |> max(low) |> min(high)
    else
      case align do
        :start -> low
        :center -> (first + last - size) / 2
      end
    end
  end

  defp layout_roots(ids, connections, opts) do
    adj = undirected_adj(ids, connections)
    seeds = tree_roots(ids, connections, opts)
    seen = bfs_reachable(:queue.from_list(seeds), adj, MapSet.new(seeds))

    Enum.reduce(Enum.sort(ids), {seeds, seen}, fn id, {roots, seen} ->
      if MapSet.member?(seen, id) do
        {roots, seen}
      else
        component = bfs_reachable(:queue.from_list([id]), adj, MapSet.new([id]))
        {roots ++ [id], MapSet.union(seen, component)}
      end
    end)
    |> elem(0)
  end

  @spec descendant_flags(map(), term()) :: map()
  defp descendant_flags(children, id) do
    collect_descendants(
      :queue.from_list(Map.get(children, id, [])),
      children,
      %{}
    )
  end

  @spec collect_descendants(:queue.queue(), map(), map()) :: map()
  defp collect_descendants(queue, children, seen) do
    case :queue.out(queue) do
      {:empty, _} ->
        seen

      {{:value, id}, rest} ->
        if Map.has_key?(seen, id) do
          collect_descendants(rest, children, seen)
        else
          seen = Map.put(seen, id, true)
          kids = :queue.from_list(Map.get(children, id, []))
          collect_descendants(:queue.join(rest, kids), children, seen)
        end
    end
  end

  defp undirected_adj(ids, connections) do
    base =
      Enum.reduce(connections, %{}, fn {_conn, from, to}, acc ->
        if from.id == to.id do
          Map.put_new(acc, from.id, [])
        else
          acc
          |> Map.update(from.id, [to.id], &[to.id | &1])
          |> Map.update(to.id, [from.id], &[from.id | &1])
        end
      end)

    Enum.reduce(ids, base, fn id, acc ->
      acc
      |> Map.put_new(id, [])
      |> Map.update!(id, &(&1 |> Enum.uniq() |> Enum.sort()))
    end)
  end

  defp tree_roots(ids, connections, opts) do
    case Keyword.get(opts, :root_id) do
      nil ->
        component_roots(ids, connections)

      root_id ->
        if root_id in ids, do: [root_id], else: [ids |> Enum.sort() |> hd()]
    end
  end

  defp component_roots(ids, connections) do
    adj = undirected_adj(ids, connections)

    incoming =
      Enum.reduce(connections, MapSet.new(), fn {_conn, _from, to}, acc ->
        MapSet.put(acc, to.id)
      end)

    ids
    |> Enum.sort()
    |> Enum.reduce({[], MapSet.new()}, fn id, {roots, seen} ->
      if MapSet.member?(seen, id) do
        {roots, seen}
      else
        component = bfs_reachable(:queue.from_list([id]), adj, MapSet.new([id]))

        root =
          component
          |> Enum.sort()
          |> Enum.find(id, &(!MapSet.member?(incoming, &1)))

        {roots ++ [root], MapSet.union(seen, component)}
      end
    end)
    |> elem(0)
  end

  defp spanning_tree(adj, roots, ids) do
    depths = Map.new(roots, &{&1, 0})
    parent = Map.new(roots, &{&1, nil})
    children = Map.new(ids, &{&1, []})
    queue = :queue.from_list(roots)
    visited = MapSet.new(roots)

    {depths, parent, children, visited} =
      bfs_fill(queue, adj, visited, depths, parent, children)

    {depths, parent, children, _visited, roots} =
      Enum.reduce(Enum.sort(ids), {depths, parent, children, visited, roots}, fn
        id, {dep, par, ch, vis, roots} ->
          if MapSet.member?(vis, id) do
            {dep, par, ch, vis, roots}
          else
            dep = Map.put(dep, id, 0)
            par = Map.put(par, id, nil)
            vis = MapSet.put(vis, id)

            {dep, par, ch, vis} = bfs_fill(:queue.from_list([id]), adj, vis, dep, par, ch)

            {dep, par, ch, vis, roots ++ [id]}
          end
      end)

    {parent, children, depths, roots}
  end

  defp bfs_fill(queue, adj, visited, depths, parent, children) do
    case :queue.out(queue) do
      {:empty, _} ->
        {depths, parent, children, visited}

      {{:value, id}, rest} ->
        depth = Map.fetch!(depths, id)

        {queue, visited, depths, parent, children} =
          Enum.reduce(Map.get(adj, id, []), {rest, visited, depths, parent, children}, fn
            neighbor, {q, vis, dep, par, ch} ->
              if MapSet.member?(vis, neighbor) do
                {q, vis, dep, par, ch}
              else
                vis = MapSet.put(vis, neighbor)
                dep = Map.put(dep, neighbor, depth + 1)
                par = Map.put(par, neighbor, id)
                ch = Map.update!(ch, id, &(&1 ++ [neighbor]))
                {:queue.in(neighbor, q), vis, dep, par, ch}
              end
          end)

        bfs_fill(queue, adj, visited, depths, parent, children)
    end
  end

  defp assign_x_index(roots, children) do
    {positions, _} =
      Enum.reduce(roots, {%{}, 0}, fn root, {pos, counter} ->
        assign_subtree(root, children, pos, counter)
      end)

    positions
  end

  defp assign_subtree(id, children, positions, counter) do
    case Map.get(children, id, []) do
      [] ->
        {Map.put(positions, id, counter * 1.0), counter + 1}

      kids ->
        {positions, counter} =
          Enum.reduce(kids, {positions, counter}, fn kid, {pos, c} ->
            assign_subtree(kid, children, pos, c)
          end)

        mean =
          kids
          |> Enum.map(&Map.fetch!(positions, &1))
          |> Enum.sum()
          |> Kernel./(length(kids))

        {Map.put(positions, id, mean), counter}
    end
  end

  defp orient_tidy_position(orientation, depth, xi, mid, spacing) do
    x = 460.0 + (xi - mid) * 186.0 * spacing

    case orientation do
      "up" ->
        {x, 590.0 - depth * 160.0 * spacing}

      "left" ->
        {860.0 - depth * 190.0 * spacing, 325.0 + (xi - mid) * 120.0 * spacing}

      "right" ->
        {60.0 + depth * 190.0 * spacing, 325.0 + (xi - mid) * 120.0 * spacing}

      _ ->
        {x, 60.0 + depth * 160.0 * spacing}
    end
  end

  defp root_of(parents, id) do
    case Map.get(parents, id, id) do
      ^id -> id
      parent -> root_of(parents, parent)
    end
  end

  defp union(parents, a, b) do
    root_a = root_of(parents, a)
    root_b = root_of(parents, b)
    Map.put(parents, root_b, root_a)
  end
end
