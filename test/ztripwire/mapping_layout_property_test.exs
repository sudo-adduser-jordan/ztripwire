defmodule Ztripwire.MappingLayoutPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Ztripwire.Mapping

  @node_w elem(Mapping.node_size(), 0)
  @node_h elem(Mapping.node_size(), 1)

  defp graph do
    list_of(integer(1..12), min_length: 1, max_length: 10)
    |> map(fn ids -> ids |> Enum.uniq() |> Enum.sort() end)
    |> bind(fn ids ->
      list_of(edge(ids), max_length: 14)
      |> map(fn edges -> {ids, Enum.uniq(edges)} end)
    end)
  end

  defp collapsed_ids(ids) do
    list_of(member_of(ids), max_length: 4)
    |> map(&Enum.uniq/1)
  end

  defp uniq_integer_list(range, max_length) do
    list_of(integer(range), min_length: 1, max_length: max_length)
    |> map(fn ids -> ids |> Enum.uniq() |> Enum.sort() end)
  end

  defp edge(ids) do
    tuple({member_of(ids), member_of(ids)})
  end

  defp systems(ids) do
    Enum.map(ids, fn id ->
      %Mapping.MapSystem{id: id, solar_system_id: 31_000_000 + id, name: "S#{id}"}
    end)
  end

  defp connections(ids, edges) do
    by_id = Map.new(systems(ids), &{&1.id, &1})

    edges
    |> Enum.with_index(1)
    |> Enum.map(fn {{from, to}, index} ->
      {%Mapping.MapConnection{id: index, from_system_id: from, to_system_id: to},
       Map.fetch!(by_id, from), Map.fetch!(by_id, to)}
    end)
  end

  property "tree_layout positions every system exactly once" do
    check all({ids, edges} <- graph()) do
      layout = Mapping.tree_layout(systems(ids), connections(ids, edges))

      assert Enum.sort(Map.keys(layout)) == Enum.sort(ids)

      assert Enum.all?(layout, fn {_id, %{x: x, y: y}} ->
               is_float(x) and is_float(y)
             end)
    end
  end

  property "isolated systems all sit on the root row" do
    check all(
            ids <- uniq_integer_list(1..12, 8),
            orientation <- member_of(~w(top bottom left right))
          ) do
      layout = Mapping.tree_layout(systems(ids), [], orientation)

      axes =
        layout
        |> Map.values()
        |> Enum.map(fn %{x: x, y: y} ->
          if orientation in ["left", "right"], do: x, else: y
        end)
        |> Enum.uniq()

      assert length(axes) == 1
    end
  end

  property "border_point stays inside the node and mirrors across both axes" do
    check all(angle <- integer(0..359)) do
      {x, y} = Mapping.border_point(angle)
      {mirror_x, mirror_y} = Mapping.border_point(180 - angle)

      assert x >= 0 and x <= @node_w
      assert y >= 0 and y <= @node_h
      assert_in_delta mirror_x, @node_w - x, 0.11
      assert_in_delta mirror_y, y, 0.11
    end
  end

  property "cycle_connection_ids hides exactly the edges that close a loop" do
    check all({ids, edges} <- graph()) do
      conns = connections(ids, edges)
      cycle = Mapping.cycle_connection_ids(conns)

      expected = length(edges) - length(ids) + components(ids, edges)

      assert MapSet.size(cycle) == expected
      assert MapSet.subset?(cycle, MapSet.new(conns, fn {conn, _, _} -> conn.id end))
    end
  end

  property "collapse_hidden_ids never hides the root and only hides known systems" do
    check all({ids, edges} <- graph(), collapsed <- collapsed_ids(ids)) do
      systems = systems(ids)
      conns = connections(ids, edges)
      root = Enum.min(ids)

      hidden = Mapping.collapse_hidden_ids(systems, conns, collapsed, root_id: root)

      assert MapSet.subset?(hidden, MapSet.new(ids))
      refute MapSet.member?(hidden, root)
    end
  end

  property "collapse_hidden_ids grows with the collapsed set" do
    check all(
            {ids, edges} <- graph(),
            first <- member_of(ids),
            second <- member_of(ids)
          ) do
      systems = systems(ids)
      conns = connections(ids, edges)

      one = Mapping.collapse_hidden_ids(systems, conns, [first])
      both = Mapping.collapse_hidden_ids(systems, conns, [first, second])

      assert MapSet.subset?(one, both)
    end
  end

  property "clamp_pan keeps the viewport inside the padded chain" do
    check all(
            pan <- tuple({integer(-20_000..20_000), integer(-20_000..20_000)}),
            zoom <- member_of([0.8, 1.0, 1.5, 2.0]),
            ids <- uniq_integer_list(1..6, 6)
          ) do
      systems =
        Enum.map(ids, fn id ->
          %Mapping.MapSystem{id: id, x: id * 180.0, y: id * 120.0}
        end)

      {x, y} = pan
      {clamped_x, clamped_y} = Mapping.clamp_pan(systems, x, y, zoom)
      {view_w, view_h} = Mapping.view_size(zoom)

      min_x = Enum.min_by(systems, & &1.x).x
      max_x = Enum.max_by(systems, & &1.x).x + @node_w
      min_y = Enum.min_by(systems, & &1.y).y
      max_y = Enum.max_by(systems, & &1.y).y + @node_h

      if max_x - min_x + 80.0 > view_w do
        assert clamped_x >= min_x - 40.0
        assert clamped_x + view_w <= max_x + 40.0
      else
        assert_in_delta clamped_x, (min_x + max_x - view_w) / 2, 0.001
      end

      if max_y - min_y + 80.0 > view_h do
        assert clamped_y >= min_y - 40.0
        assert clamped_y + view_h <= max_y + 40.0
      else
        assert_in_delta clamped_y, min_y - 40.0, 0.001
      end
    end
  end

  defp components(ids, edges) do
    parents = Map.new(ids, &{&1, &1})

    parents =
      Enum.reduce(edges, parents, fn {from, to}, acc ->
        from_root = root(acc, from)
        to_root = root(acc, to)

        if from_root == to_root, do: acc, else: Map.put(acc, from_root, to_root)
      end)

    ids
    |> Enum.map(&root(parents, &1))
    |> Enum.uniq()
    |> length()
  end

  defp root(parents, id) do
    case Map.get(parents, id) do
      parent when parent == id -> id
      nil -> id
      parent -> root(parents, parent)
    end
  end
end
