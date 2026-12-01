defmodule Ztripwire.FavoritesTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Favorites
  alias Ztripwire.Mapping.MapSystem
  alias Ztripwire.Systems.{Catalog, Gates}

  @jita 30_000_142
  @perimeter 30_000_144
  @ikuchi 30_000_138
  @rens 30_000_126
  @hirtamon 30_000_133
  @ec 30_000_020
  @amarr 30_002_187

  setup do
    Gates.clear()
    Catalog.clear()

    on_exit(fn ->
      Gates.clear()
      Catalog.clear()
    end)

    :ok
  end

  test "roots every favorite leaf at the requested chain system" do
    seed()
    seed_gates()

    systems = [
      system(1, @jita, "Jita"),
      system(2, @amarr, "Amarr"),
      system(3, 31_000_001, "J150321")
    ]

    leaves = Favorites.leaves([@perimeter, @rens, @ec], systems, root_solar: @jita)

    assert Enum.map(leaves, & &1.parent.solar_system_id) |> Enum.uniq() == [@jita]

    assert Enum.map(leaves, &{&1.system.solar_system_id, &1.jumps, &1.route_class}) == [
             {@ec, 3, "NS"},
             {@rens, 2, "LS"},
             {@perimeter, 1, "HS"}
           ]

    assert leaves |> Enum.map(& &1.system.id) |> Enum.sort() == [-3, -2, -1]
  end

  test "skips favorites already on the chain and wormhole favorites" do
    seed()
    seed_gates()
    systems = [system(1, @jita, "Jita"), system(2, @perimeter, "Perimeter")]

    assert Favorites.leaves([@jita, 31_000_001], systems, root_solar: @jita) == []
  end

  test "returns no leaves without a k-space root or gate data" do
    seed()
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    assert Favorites.leaves([@perimeter], systems) == []
    assert Favorites.leaves([@perimeter], systems, root_solar: 31_000_001) == []
    assert Favorites.leaves([@perimeter], systems, root_solar: @jita) == []
  end

  test "omits favorites without a gate route" do
    seed()
    Gates.put_stargates([{@jita, @perimeter}])
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    leaves = Favorites.leaves([@perimeter, @ec], systems, root_solar: @jita)

    assert Enum.map(leaves, & &1.system.solar_system_id) == [@perimeter]
  end

  test "plan/3 explains why a chain shows no favorite leaves" do
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    assert Favorites.plan([], systems) == {:error, :no_favorites}

    assert Favorites.plan([@perimeter], systems) == {:error, :no_gates}

    seed()
    Gates.put_stargates([{@jita, 30_000_013}])
    assert Favorites.plan([@perimeter], systems, root_solar: 31_000_001) == {:error, :no_anchor}

    assert Favorites.plan([@jita, 31_000_001], systems) == {:error, :on_chain}

    assert Favorites.plan([@ec], systems) == {:error, :no_route}

    Gates.put_stargates([{@jita, @perimeter}])
    assert {:ok, [leaf]} = Favorites.plan([@perimeter], systems)
    assert {leaf.system.solar_system_id, leaf.jumps, leaf.system.id} == {@perimeter, 1, -1}
  end

  test "plan/3 hangs a leaf off every k-space chain system" do
    seed()
    Gates.put_stargates([{@jita, @perimeter}, {@amarr, @perimeter}])
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    assert {:ok, leaves} = Favorites.plan([@perimeter], systems)

    assert Enum.map(leaves, &{&1.parent.solar_system_id, &1.jumps, &1.system.id}) == [
             {@jita, 1, -1},
             {@amarr, 1, -2}
           ]
  end

  test "orders leaves by chain system and then by favorite" do
    seed()
    Gates.put_stargates([{@jita, @perimeter}, {@amarr, @perimeter}, {@jita, @ec}, {@amarr, @ec}])
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    assert {:ok, leaves} = Favorites.plan([@perimeter, @ec], systems)

    assert Enum.map(leaves, &{&1.parent.solar_system_id, &1.system.solar_system_id, &1.system.id}) ==
             [
               {@jita, @ec, -1},
               {@jita, @perimeter, -2},
               {@amarr, @ec, -3},
               {@amarr, @perimeter, -4}
             ]
  end

  test "drops favorites missing from the gate table" do
    seed()
    Gates.put_stargates([{@jita, @perimeter}])
    systems = [system(1, @jita, "Jita"), system(2, @amarr, "Amarr")]

    assert {:ok, leaves} = Favorites.plan([@perimeter, 30_999_999], systems, root_solar: @jita)
    assert Enum.map(leaves, & &1.system.solar_system_id) == [@perimeter]

    assert Favorites.plan([30_999_999], systems, root_solar: @jita) == {:error, :no_route}
  end

  test "caps favorites at ten systems" do
    assert Favorites.max() == 10
  end

  defp seed_gates do
    Gates.put_stargates([
      {@jita, @perimeter},
      {@jita, @ikuchi},
      {@ikuchi, @rens},
      {@ikuchi, @hirtamon},
      {@hirtamon, @ec}
    ])
  end

  defp system(id, solar_system_id, name) do
    %MapSystem{id: id, solar_system_id: solar_system_id, name: name, security: 0.5}
  end

  defp seed do
    Catalog.put_systems([
      %{solar_system_id: @jita, name: "Jita", security: 0.9},
      %{solar_system_id: @perimeter, name: "Perimeter", security: 1.0},
      %{solar_system_id: @ikuchi, name: "Ikuchi", security: 0.6},
      %{solar_system_id: @rens, name: "Rens", security: 0.4},
      %{solar_system_id: @hirtamon, name: "Hirtamon", security: 0.6},
      %{solar_system_id: @ec, name: "EC-P8R", security: -0.3},
      %{solar_system_id: @amarr, name: "Amarr", security: 1.0}
    ])
  end
end
