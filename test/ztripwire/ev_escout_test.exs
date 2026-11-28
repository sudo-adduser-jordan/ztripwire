defmodule Ztripwire.EVEScoutTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.{Accounts, EVEScout, Mapping, Masks}

  setup do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 700_123, name: "Scout"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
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

  test "imports Thera, far systems, connections and signatures", %{
    character: character,
    map: map
  } do
    entries = [
      entry(%{}),
      entry(%{
        "out_system_id" => 31_001_815,
        "out_system_name" => "J143557",
        "wh_type" => "L031",
        "remaining_hours" => 2,
        "out_signature" => "UME-672"
      })
    ]

    assert {:ok, %{imported: 2, thera: thera}} = EVEScout.import(map, entries, character)
    assert thera.solar_system_id == Mapping.thera_solar_system_id()

    turnur = Mapping.get_system_by_solar(map.mask_id, 30_002_086)
    far = Mapping.get_system_by_solar(map.mask_id, 31_001_815)
    assert turnur
    assert far

    connection = Mapping.connection_between(map.mask_id, thera.id, turnur.id)
    assert connection.hole_type == "J377"
    assert connection.source == "eve-scout"
    assert connection.time_status == "stable"
    assert connection.mass_status == "stable"

    assert %{source: "eve-scout", type_name: "EVE-Scout Wormhole (J377)"} =
             Mapping.get_signature_by_sig_id(thera.id, "KMR-176")

    assert %{source: "eve-scout"} = Mapping.get_signature_by_sig_id(turnur.id, "JQK-719")
  end

  test "anchors a detached Thera component to the home system", %{
    character: character,
    map: map
  } do
    {:ok, home} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, map} =
      Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id, home_name: home.name})

    assert {:ok, %{imported: 1, thera: thera}} = EVEScout.import(map, [entry(%{})], character)
    assert Mapping.connection_between(map.mask_id, thera.id, home.id)
  end

  test "re-import replaces only EVE-Scout links", %{character: character, map: map} do
    first = entry(%{})
    second = entry(%{"out_system_id" => 30_000_142, "out_system_name" => "Jita"})

    assert {:ok, %{imported: 2}} = EVEScout.import(map, [first, second], character)
    assert {:ok, %{imported: 1}} = EVEScout.import(map, [first], character)

    thera = Mapping.get_system_by_solar(map.mask_id, Mapping.thera_solar_system_id())
    turnur = Mapping.get_system_by_solar(map.mask_id, 30_002_086)
    jita = Mapping.get_system_by_solar(map.mask_id, 30_000_142)

    assert Mapping.connection_between(map.mask_id, thera.id, turnur.id)
    refute Mapping.connection_between(map.mask_id, thera.id, jita.id)
    assert Mapping.get_signature_by_sig_id(jita.id, "JQK-719") == nil
  end
end
