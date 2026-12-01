defmodule Ztripwire.EVEScoutTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.{EVEScout, Mapping}
  alias Ztripwire.Mapping.MapConnection

  setup do
    {:ok, character} = Ztripwire.Accounts.upsert_character(%{eve_id: 700_123, name: "Scout"})
    {:ok, mask} = Ztripwire.Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Home", mask_id: mask.id})

    %{character: character, mask: mask, map: map}
  end

  defp entry(attrs) do
    Map.merge(
      %{
        "in_system_id" => Mapping.thera_solar_system_id(),
        "in_system_name" => "Thera",
        "out_system_id" => 30_002_086,
        "out_system_name" => "Turnur",
        "in_signature" => "KMR-176",
        "out_signature" => "JQK-719",
        "wh_type" => "J377",
        "remaining_hours" => 7,
        "created_at" => "2026-11-27T14:03:34.000Z",
        "expires_at" => "2026-11-28T15:03:34.000Z"
      },
      attrs
    )
  end

  test "fetches the live signature payload" do
    previous = Application.get_env(:ztripwire, EVEScout)

    Application.put_env(:ztripwire, EVEScout,
      enabled: true,
      url: "https://eve-scout.test/signatures",
      req_options: [plug: {Req.Test, __MODULE__}]
    )

    on_exit(fn -> Application.put_env(:ztripwire, EVEScout, previous) end)

    Req.Test.stub(__MODULE__, fn conn ->
      Req.Test.json(conn, [entry(%{"out_system_name" => "Turnur"})])
    end)

    assert {:ok, [%{"out_system_name" => "Turnur"}]} = EVEScout.signatures()
  end

  test "keeps only signatures that touch Thera" do
    links = [
      entry(%{}),
      entry(%{
        "in_system_id" => 30_002_086,
        "in_system_name" => "Turnur",
        "out_system_id" => 30_000_142,
        "out_system_name" => "Jita"
      })
    ]

    assert [%{"out_system_id" => 30_002_086}] = EVEScout.thera_links(links)
  end

  test "overlay links Thera only to systems already on the chain", %{map: map} do
    {:ok, turnur} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_002_086, name: "Turnur"})

    chain = Mapping.list_chain_systems(map, true)
    entries = [entry(%{}), entry(%{"out_system_id" => 31_001_815})]

    %{systems: systems, connections: connections} = EVEScout.overlay(entries, chain)

    assert [%MapConnection{} = connection] = connections
    assert connection.from_system_id < 0
    assert connection.to_system_id == turnur.id
    assert connection.hole_type == "J377"
    assert connection.source == "eve-scout"

    assert [%{solar_system_id: solar}] = systems
    assert solar == Mapping.thera_solar_system_id()

    refute Mapping.get_system_by_solar(map.mask_id, Mapping.thera_solar_system_id())
  end

  test "overlay prefers Thera when it is already on the chain", %{map: map} do
    {:ok, thera} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: Mapping.thera_solar_system_id(),
        name: Mapping.thera_name()
      })

    {:ok, _turnur} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_002_086, name: "Turnur"})

    chain = Mapping.list_chain_systems(map, true)

    %{systems: systems, connections: [connection]} = EVEScout.overlay([entry(%{})], chain)

    assert systems == []
    assert connection.from_system_id == thera.id
  end

  test "overlay is empty when no EVE-Scout link touches the chain", %{map: map} do
    chain = Mapping.list_chain_systems(map, true)

    assert %{systems: [], connections: []} =
             EVEScout.overlay([entry(%{"out_system_id" => 30_000_142})], chain)
  end
end
