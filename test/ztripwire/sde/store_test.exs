defmodule Ztripwire.Sde.StoreTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Sde.Store

  setup do
    on_exit(fn -> Store.clear() end)
    Store.clear()
    :ok
  end

  test "put and get round-trips each SDE kind" do
    :ok = Store.put_systems([%{solar_system_id: 30_000_142, name: "Jita", security: 0.9}])
    :ok = Store.put_constellations([%{constellation_id: 20_000_020, name: "Kimotoro"}])
    :ok = Store.put_regions([%{region_id: 10_000_002, name: "The Forge"}])
    :ok = Store.put_types([%{type_id: 582, name: "Bantam"}])

    assert %{name: "Jita"} = Store.system(30_000_142)
    assert %{name: "Kimotoro"} = Store.constellation(20_000_020)
    assert %{name: "The Forge"} = Store.region(10_000_002)
    assert %{name: "Bantam"} = Store.type(582)

    assert Store.system(1) == nil
    assert Store.system(nil) == nil
    assert Store.type("582") == nil
    assert Store.loaded?()
  end

  test "clear empties every table" do
    :ok = Store.put_systems([%{solar_system_id: 30_000_142, name: "Jita"}])
    assert Store.loaded?()

    :ok = Store.clear()

    assert Store.system(30_000_142) == nil
    refute Store.loaded?()
  end

  test "refresh loads regions, constellations, systems and ship types from a directory" do
    dir = Path.join(System.tmp_dir!(), "sde-store-#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(dir) end)
    File.mkdir_p!(dir)

    write_fixture(dir, "_sde.jsonl", [sde_fixture()])
    write_fixture(dir, "mapRegions.jsonl", [region_fixture()])
    write_fixture(dir, "mapConstellations.jsonl", [constellation_fixture()])
    write_fixture(dir, "mapSolarSystems.jsonl", [system_fixture()])
    write_fixture(dir, "groups.jsonl", [group_fixture()])
    write_fixture(dir, "categories.jsonl", [category_fixture()])
    write_fixture(dir, "types.jsonl", [type_fixture(), module_fixture()])

    assert {:ok, %{systems: 1, regions: 1, constellations: 1, types: 1}} = Store.refresh(dir)

    assert %{name: "Jita", security: 0.9, constellation_id: 20_000_020, region_id: 10_000_002} =
             Store.system(30_000_142)

    assert %{name: "Kimotoro"} = Store.constellation(20_000_020)
    assert %{name: "The Forge"} = Store.region(10_000_002)
    assert %{name: "Bantam"} = Store.type(582)
    assert Store.type(1201) == nil
  end

  test "refresh reports a missing directory" do
    assert {:error, :missing_dir} = Store.refresh("/nonexistent/sde-dir")
  end

  defp write_fixture(dir, file, rows) do
    content = Enum.map_join(rows, "\n", &Jason.encode!/1)
    File.write!(Path.join(dir, file), content <> "\n")
  end

  defp sde_fixture do
    %{"buildNumber" => 1, "releaseDate" => "2026-11-27"}
  end

  defp region_fixture do
    %{"_key" => 10_000_002, "name" => %{"en" => "The Forge"}, "factionID" => 500_001}
  end

  defp constellation_fixture do
    %{
      "_key" => 20_000_020,
      "name" => %{"en" => "Kimotoro"},
      "regionID" => 10_000_002,
      "factionID" => 500_001
    }
  end

  defp system_fixture do
    %{
      "_key" => 30_000_142,
      "name" => %{"en" => "Jita"},
      "securityStatus" => 0.9,
      "securityClass" => "B",
      "regionID" => 10_000_002,
      "constellationID" => 20_000_020
    }
  end

  defp group_fixture do
    %{"_key" => 25, "name" => %{"en" => "Frigate"}, "categoryID" => 6}
  end

  defp category_fixture do
    %{"_key" => 6, "name" => %{"en" => "Ship"}}
  end

  defp type_fixture do
    %{"_key" => 582, "name" => %{"en" => "Bantam"}, "groupID" => 25}
  end

  defp module_fixture do
    %{"_key" => 1201, "name" => %{"en" => "Armor Plating"}, "groupID" => 88}
  end
end
