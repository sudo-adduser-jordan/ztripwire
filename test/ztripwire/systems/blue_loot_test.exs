defmodule Ztripwire.Systems.BlueLootTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Systems.{BlueLoot, Catalog, Gates}

  setup do
    Gates.clear()
    Catalog.clear()

    on_exit(fn ->
      Gates.clear()
      Catalog.clear()
    end)

    :ok
  end

  test "finds the closest blue loot buyer over the gate graph" do
    seed_catalog()
    Gates.put_stargates([{30_000_142, 30_000_138}, {30_000_138, 30_000_133}])

    assert BlueLoot.nearest(30_000_142) == %{
             solar_system_id: 30_000_133,
             name: "Hirtamon",
             jumps: 2
           }
  end

  test "prefers the buyer with the fewest jumps" do
    seed_catalog()
    Catalog.put_systems([%{solar_system_id: 30_000_017, name: "Nearby", security: 0.5}])

    Gates.put_stargates([
      {30_000_142, 30_000_017},
      {30_000_142, 30_000_138},
      {30_000_138, 30_000_133}
    ])

    assert BlueLoot.nearest(30_000_142) == %{
             solar_system_id: 30_000_017,
             name: "Nearby",
             jumps: 1
           }
  end

  test "a blue loot buyer is zero jumps away from itself" do
    seed_catalog()

    assert BlueLoot.nearest(30_000_133) == %{
             solar_system_id: 30_000_133,
             name: "Hirtamon",
             jumps: 0
           }
  end

  test "wormhole space has no blue loot buyer" do
    assert BlueLoot.nearest(31_000_005) == nil
  end

  test "no gate data means no route" do
    seed_catalog()

    assert BlueLoot.nearest(30_000_142) == nil
  end

  test "a system with no route to a buyer returns nil" do
    seed_catalog()
    Gates.put_stargates([{30_000_142, 30_000_144}])

    assert BlueLoot.nearest(30_000_142) == nil
  end

  defp seed_catalog do
    Catalog.put_systems([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_138, name: "Ikuchi", security: 0.7},
      %{solar_system_id: 30_000_133, name: "Hirtamon", security: 0.6},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])
  end
end
