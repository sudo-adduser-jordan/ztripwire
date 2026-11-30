defmodule Ztripwire.Favorites do
  alias Ztripwire.Mapping.MapSystem
  alias Ztripwire.Systems
  alias Ztripwire.Systems.{Catalog, Gates}

  @w_space_min 31_000_000
  @security_classes ~w(HS LS NS)

  def leaves(favorite_ids, systems, opts \\ []) do
    case plan(favorite_ids, systems, opts) do
      {:ok, leaves} -> leaves
      {:error, _reason} -> []
    end
  end

  def plan(favorite_ids, systems, opts \\ []) do
    roots = roots(chain_targets(systems), Keyword.get(opts, :root_solar))

    on_chain =
      systems
      |> Enum.map(& &1.solar_system_id)
      |> MapSet.new()

    favorites =
      favorite_ids
      |> Enum.map(&normalize_id/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.sort()

    candidates = Enum.reject(favorites, &(MapSet.member?(on_chain, &1) or not kspace?(&1)))

    cond do
      favorites == [] -> {:error, :no_favorites}
      not Gates.loaded?() -> {:error, :no_gates}
      roots == [] -> {:error, :no_anchor}
      candidates == [] -> {:error, :on_chain}
      true -> route_leaves(roots, candidates)
    end
  end

  defp roots(targets, root_solar) when is_integer(root_solar) do
    Enum.filter(targets, &(&1.solar_system_id == root_solar))
  end

  defp roots(targets, _root_solar), do: targets

  defp route_leaves(roots, candidates) do
    leaves =
      roots
      |> Enum.flat_map(fn root ->
        found = route(root.solar_system_id, candidates)

        Enum.flat_map(candidates, fn solar ->
          case Map.get(found, solar) do
            nil ->
              []

            %{jumps: jumps, path: path} ->
              [
                %{
                  system: leaf_system(solar),
                  parent: root,
                  jumps: jumps,
                  route_class: route_class(path)
                }
              ]
          end
        end)
      end)
      |> Enum.with_index(1)
      |> Enum.map(fn {leaf, index} ->
        %{leaf | system: %{leaf.system | id: -index}}
      end)

    case leaves do
      [] -> {:error, :no_route}
      leaves -> {:ok, leaves}
    end
  end

  defp chain_targets(systems) do
    if Gates.loaded?() do
      systems
      |> Enum.filter(&(kspace?(&1.solar_system_id) and not Map.get(&1, :unknown, false)))
      |> Enum.uniq_by(& &1.solar_system_id)
    else
      []
    end
  end

  defp route(start, targets) do
    walk(
      :queue.from_list([{start, 0, [start]}]),
      MapSet.new([start]),
      %{},
      MapSet.new(targets)
    )
  end

  defp walk(queue, seen, found, target_set) do
    case :queue.out(queue) do
      {:empty, _queue} ->
        found

      {{:value, {node, jumps, path}}, rest} ->
        found =
          if MapSet.member?(target_set, node) do
            Map.put_new(found, node, %{jumps: jumps, path: path})
          else
            found
          end

        if MapSet.subset?(target_set, MapSet.new(Map.keys(found))) do
          found
        else
          {rest, seen} =
            node
            |> Gates.neighbors()
            |> Enum.reject(&MapSet.member?(seen, &1))
            |> Enum.reduce({rest, seen}, fn neighbor, {queue, seen} ->
              {:queue.in({neighbor, jumps + 1, [neighbor | path]}, queue),
               MapSet.put(seen, neighbor)}
            end)

          walk(rest, seen, found, target_set)
        end
    end
  end

  defp route_class(path) do
    classes = Enum.map(path, &class_for/1)

    if classes != [] and Enum.all?(classes, &(&1 in @security_classes)) do
      cond do
        "NS" in classes -> "NS"
        "LS" in classes -> "LS"
        true -> "HS"
      end
    end
  end

  defp class_for(solar_system_id) do
    case Catalog.get(solar_system_id) do
      %{security: security} when is_number(security) ->
        Systems.display_class(%{solar_system_id: solar_system_id, security: security})

      _ ->
        nil
    end
  end

  defp leaf_system(solar_system_id) do
    %MapSystem{
      solar_system_id: solar_system_id,
      name: Systems.name_for(solar_system_id),
      security: security(solar_system_id),
      favorite: true
    }
  end

  defp security(solar_system_id) do
    case Catalog.get(solar_system_id) do
      %{security: security} -> security
      _ -> nil
    end
  end

  defp kspace?(solar_system_id),
    do: is_integer(solar_system_id) and solar_system_id < @w_space_min

  defp normalize_id(id) when is_integer(id), do: id

  defp normalize_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {value, ""} -> value
      _ -> nil
    end
  end

  defp normalize_id(_id), do: nil
end
