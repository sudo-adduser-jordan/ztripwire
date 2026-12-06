defmodule Ztripwire.DemoTest do
  use ExUnit.Case, async: true

  alias Ztripwire.Demo
  alias Ztripwire.Demo.Fixture
  alias Ztripwire.Layouts

  test "the fixture builds the demo chain in memory" do
    state = Demo.fixture()
    mask = Demo.default_mask(state)
    map = hd(Demo.list_maps_for_mask(state, mask.id))

    assert state.character.name == "Demo User"
    assert mask.kind == "corporation"
    assert mask.name == "Demo Corporation"
    assert map.home_solar_system_id == 31_000_001
    assert map.home_name == "J150321"

    systems = Demo.list_systems(state, map.mask_id)
    assert length(systems) == 27
    assert length(Demo.list_chain_systems(state, map, false)) == 27
    assert Enum.count(systems, & &1.unknown) == 2

    jita = Enum.find(systems, &(&1.name == "Jita"))
    notes = Demo.list_comments(state, jita.id)
    assert Enum.map(notes, & &1.body) |> Enum.any?(&String.starts_with?(&1, "# Shortcuts"))
  end

  test "the fixture seeds favorites that become off chain leaves" do
    state = Demo.fixture()

    assert state.settings.favorite_systems == [31_000_001, 30_002_053, 30_000_144, 30_001_363]
    refute state.settings.show_favorites

    systems = Demo.list_systems(state, Demo.default_mask(state).id)

    assert Enum.find(systems, &(&1.name == "J150321")).favorite
    assert Enum.find(systems, &(&1.name == "Dodixie")).solar_system_id == 30_002_659
    assert Enum.find(systems, &(&1.name == "Rens")).solar_system_id == 30_002_510
    assert Enum.find(systems, &(&1.name == "Tama")).solar_system_id == 30_002_813
    assert Enum.find(systems, &(&1.name == "1DQ1-A")).solar_system_id == 30_004_759
  end

  test "the fixture builds private, public and corporation masks with their own chains" do
    state = Demo.fixture()
    masks = Demo.list_masks_for_character(state)

    assert Enum.map(masks, & &1.kind) == ["personal", "public", "corporation"]
    assert Enum.map(masks, & &1.name) == ["Private", "Public", "Demo Corporation"]

    for mask <- masks do
      [map | _] = Demo.list_maps_for_mask(state, mask.id)
      systems = Demo.list_systems(state, mask.id)
      assert map.mask_id == mask.id
      assert systems != []
      assert Enum.all?(systems, &(&1.mask_id == mask.id))
    end

    [private, public, corporation] = masks
    assert length(Demo.list_systems(state, private.id)) == 6
    assert length(Demo.list_systems(state, public.id)) == 7
    assert length(Demo.list_systems(state, corporation.id)) == 27
  end

  test "the demo corporation mask carries a second map view" do
    state = Demo.fixture()
    corporation = Demo.default_mask(state)
    maps = Demo.list_maps_for_mask(state, corporation.id)

    assert Enum.map(maps, & &1.name) == ["Demo", "Trade Hub"]
    [primary, trade_hub] = maps
    assert trade_hub.home_name == "Jita"

    primary_systems = Demo.list_chain_systems(state, primary, false)
    trade_systems = Demo.list_chain_systems(state, trade_hub, false)

    primary_home = Enum.find(primary_systems, &(&1.alias == "Home"))
    trade_home = Enum.find(trade_systems, &(&1.name == "Jita"))

    assert primary_home.y == Enum.min_by(primary_systems, & &1.y).y
    assert trade_home.y == Enum.min_by(trade_systems, & &1.y).y
  end

  test "every demo view derives its positions with the shared tree layout" do
    state = Demo.fixture()

    for view <- state.maps do
      systems = Demo.list_chain_systems(state, view, false)
      root = Enum.find(systems, &(&1.solar_system_id == view.home_solar_system_id))

      assert root, "#{view.name} should have its home system"

      assert root.y == Enum.min_by(systems, & &1.y).y,
             "#{view.name} should put its home on the top row"

      assert Enum.all?(systems, &(&1.y >= root.y)),
             "#{view.name} should not place nodes above the home row"

      fixture = Enum.find(state.systems, &(&1.id == root.id))

      refute {root.x, root.y} == {fixture.x, fixture.y},
             "#{view.name} should not use the fixture coordinates"
    end
  end

  test "demo mask membership and corporation data are seeded" do
    state = Demo.fixture()
    [private, public, corporation] = Demo.list_masks_for_character(state)

    assert Enum.map(Demo.members(state, private.id), & &1.name) == [
             "Demo User",
             "Nova Kess",
             "Iris Vale"
           ]

    assert Enum.any?(Demo.members(state, public.id), &(&1.name == "Demo User"))
    assert Enum.count(Demo.members(state, corporation.id)) == 14
    assert Enum.any?(Demo.members(state, corporation.id), &(&1.name == "Guest Pilot"))
    assert Demo.mask_corporation_ids(state, corporation) == [98_500_001]
    assert [%{id: 98_500_001, name: "Demo Corporation"}] = Demo.corporations(state)

    admin_masks = Demo.list_admin_masks(state)
    assert Enum.map(admin_masks, & &1.kind) == ["public", "corporation"]
  end

  test "the fixture loops one hole between the C6 and Amarr" do
    state = Demo.fixture()
    map = hd(state.maps)
    connections = Demo.list_connections_with_endpoints(state, map.mask_id)

    assert length(connections) == 27

    cycle = Ztripwire.Mapping.cycle_connection_ids(connections)
    assert MapSet.size(cycle) == 1

    {_conn, from, to} =
      Enum.find(connections, fn {conn, _from, _to} -> MapSet.member?(cycle, conn.id) end)

    assert Enum.sort([from.name, to.name]) == ["Amarr", "J150325"]
  end

  test "the loop does not flatten the Jita C1 exit" do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    connections = Demo.list_connections_with_endpoints(state, map.mask_id)
    home = Enum.find(systems, &(&1.alias == "Home"))

    positions =
      Ztripwire.Mapping.tree_layout(systems, connections, "down", 1.0, root_id: home.id)

    jita = Enum.find(systems, &(&1.name == "Jita"))
    c1 = Enum.find(systems, &(&1.name == "J150326"))

    assert positions[jita.id].y > positions[c1.id].y
  end

  test "the Trade Hub view lays out without the loop-closing edge" do
    state = Demo.fixture()
    trade = Enum.find(state.maps, &(&1.name == "Trade Hub"))
    systems = Demo.list_chain_systems(state, trade, false)
    connections = Demo.list_connections_with_endpoints(state, trade.mask_id)

    refute Enum.any?(Ztripwire.Mapping.drawn_connections(connections), fn {conn, _, _} ->
             conn.hole_type == "B520"
           end)

    amarr = Enum.find(systems, &(&1.name == "Amarr"))
    j150325 = Enum.find(systems, &(&1.name == "J150325"))
    j150330 = Enum.find(systems, &(&1.name == "J150330"))

    assert amarr.y > j150325.y
    assert amarr.y > j150330.y
  end

  test "demo occupants stack at home and the trade hubs and spread through the chain" do
    state = Demo.fixture()
    map = hd(state.maps)
    occupants = Demo.occupants(state, map.mask_id)

    assert length(occupants) == 13

    per_system = Enum.frequencies_by(occupants, & &1.system_name)
    assert per_system["J150321"] == 4
    assert per_system["Jita"] == 3
    assert per_system["Amarr"] == 2
    assert per_system["Dodixie"] == 1
    assert per_system["Rens"] == 1
    assert per_system["J150323"] == 1
    assert per_system["J150334"] == 1

    assert Enum.any?(
             occupants,
             &(&1.character_name == "Demo User" and &1.ship_name == "Cenotaph")
           )

    assert Enum.any?(
             occupants,
             &(&1.character_name == "Vexa Dural" and &1.ship_type_name == "Loki")
           )

    assert Enum.all?(occupants, &(&1.system_id && &1.solar_system_id))
  end

  test "demo mates follow tracking but not the demo character visibility" do
    state = Demo.fixture()
    map = hd(state.maps)

    {{:ok, _}, state} =
      Demo.update_character(state, state.character.id, fn _ -> %{character_on_chain: false} end)

    occupants = Demo.occupants(state, map.mask_id)
    assert length(occupants) == 12
    refute Enum.any?(occupants, &(&1.character_name == "Demo User"))

    {_result, state} = Demo.set_tracking(state, false)
    assert Demo.occupants(state, map.mask_id) == []

    {_result, state} = Demo.set_tracking(state, true)
    assert Demo.occupants(state, map.mask_id + 999) == []
  end

  test "demo occupants hide the demo character when it is untracked" do
    state = Demo.fixture()
    map = hd(state.maps)

    assert Enum.any?(Demo.occupants(state, map.mask_id), &(&1.character_name == "Demo User"))

    {{:ok, _}, state} =
      Demo.update_character(state, state.character.id, fn _ -> %{tracked: false} end)

    refute Enum.any?(Demo.occupants(state, map.mask_id), &(&1.character_name == "Demo User"))
  end

  test "paste sync updates signatures and hides detached branches" do
    state = Demo.fixture()
    map = hd(state.maps)
    system = Enum.find(state.systems, &(&1.name == "Jita"))
    entries = Ztripwire.Signatures.parse_paste(Fixture.paste())

    {{added, _updated}, state} =
      Demo.upsert_signatures(state, system, entries, state.character)

    assert added > 0

    {{_dropped, _linked, _hidden}, state} =
      Demo.sync_map_after_signature_change(state, system, [])

    assert length(Demo.list_chain_systems(state, map, false)) == 27
  end

  test "dropping a leaf wormhole hides its detached branch" do
    state = Demo.fixture()
    map = hd(state.maps)
    signature = Enum.find(state.signatures, &(&1.sig_id == "TUV-680"))
    system = Demo.get_system(state, signature.map_system_id)

    {{:ok, _}, state} = Demo.delete_signature(state, signature, state.character)

    {{dropped, _linked, hidden}, state} =
      Demo.sync_map_after_signature_change(state, system, [signature])

    assert dropped == 1
    assert hidden > 0
    assert length(Demo.list_chain_systems(state, map, false)) < 27
  end

  test "reconcile_mask/2 unhides systems reachable from home" do
    state = Demo.fixture()
    mask = Demo.default_mask(state)
    system = Enum.find(state.systems, &(&1.mask_id == mask.id and &1.name == "Jita"))

    hidden_at = DateTime.utc_now() |> DateTime.truncate(:second)

    state = %{
      state
      | systems:
          Enum.map(state.systems, fn row ->
            if row.id == system.id, do: %{row | hidden_at: hidden_at}, else: row
          end)
    }

    {%{unhidden: 1}, state} = Demo.reconcile_mask(state, mask.id)

    assert is_nil(Demo.get_system(state, system.id).hidden_at)
  end

  test "deleting a wormhole signature removes its pair" do
    state = Demo.fixture()
    signature = Enum.find(state.signatures, &(&1.sig_id == "ABC-123"))

    {{:ok, _}, state} = Demo.delete_signature(state, signature, state.character)

    refute Enum.any?(state.signatures, &(&1.sig_id == "ABC-123"))
    refute Enum.any?(state.signatures, &(&1.sig_id == "JKL-012"))
  end

  test "deleting every map of a mask reseeds only that mask" do
    state = Demo.fixture()
    corporation = Demo.default_mask(state)
    public = Enum.find(state.masks, &(&1.kind == "public"))

    state =
      Enum.reduce(Demo.list_maps_for_mask(state, corporation.id), state, fn map, state ->
        {{:ok, _}, state} = Demo.delete_map_full(state, map)
        state
      end)

    assert Demo.list_maps_for_mask(state, corporation.id) == []
    assert length(Demo.list_systems(state, corporation.id)) == 0
    assert length(Demo.list_systems(state, public.id)) == 7

    {state, fresh} = Demo.reset_map(state, corporation.id)

    assert fresh.mask_id == corporation.id
    assert [%{name: "Demo"}] = Demo.list_maps_for_mask(state, corporation.id)
    assert length(Demo.list_systems(state, fresh.mask_id)) == 27
    assert length(Demo.list_systems(state, public.id)) == 7
  end

  test "the fixture seeds a saved layout and signature life states" do
    state = Demo.fixture()

    assert Enum.any?(Demo.list_layouts(state), &(&1.name == "Scanning"))

    statuses =
      Enum.map(state.signatures, fn sig ->
        seconds = DateTime.diff(sig.expires_at, DateTime.utc_now())
        Ztripwire.Signatures.life_status(seconds)
      end)

    assert :eol in statuses
    assert :critical in statuses
    assert :expired in statuses
  end

  test "the fixture seeds node activity statistics" do
    state = Demo.fixture()
    corporation = Demo.default_mask(state)
    stats = Demo.list_system_stats(state, corporation.id)

    assert map_size(stats) > 0
    assert Enum.any?(stats, fn {_id, stat} -> stat.jumps > 0 end)
    assert Enum.any?(stats, fn {_id, stat} -> stat.kills > 0 end)
  end

  test "saved demo layouts apply and delete" do
    state = Demo.fixture()
    widgets = Layouts.default_widgets()

    {{:ok, layout}, state} = Demo.save_layout(state, "Mine", widgets)
    assert Demo.get_layout(state, "saved:#{layout.id}").name == "Mine"

    {{:ok, _}, state} = Demo.delete_layout(state, "saved:#{layout.id}")
    assert Demo.get_layout(state, "saved:#{layout.id}") == nil

    {{:error, :core}, state} = Demo.delete_layout(state, "core:default")
    assert Demo.get_layout(state, "core:default")
  end

  test "demo edits stay in the state" do
    state = Demo.fixture()
    map = hd(state.maps)
    system = Enum.find(state.systems, &(&1.name == "Jita"))

    {{:ok, _}, state} = Demo.update_system(state, system, %{favorite: true})
    assert Demo.get_system(state, system.id).favorite

    {{:ok, comment}, state} =
      Demo.create_comment(state, system, %{body: "new note"}, state.character)

    assert Enum.any?(Demo.list_comments(state, system.id), &(&1.id == comment.id))

    {{:ok, _}, state} = Demo.update_map(state, map, %{name: "Renamed"})
    assert Demo.get_map(state, map.id).name == "Renamed"
  end

  test "demo converts an unknown node and fills its system data" do
    state = Demo.fixture()
    unknown = Enum.find(state.systems, & &1.unknown)

    {{:ok, converted}, state} =
      Demo.update_system(state, unknown, %{
        solar_system_id: 31_001_663,
        name: "J231710",
        sys_class: nil
      })

    refute converted.unknown
    assert Demo.get_system(state, unknown.id).unknown == false
    assert converted.sys_class == "C4"
    assert converted.effect == "Magnetar"
    assert converted.statics == ["C247", "H900"]
    assert length(Demo.list_systems(state, unknown.mask_id)) == 27
  end

  test "the demo account carries multiple characters with presence and aggregate statistics" do
    state = Demo.fixture()

    assert Enum.map(Demo.characters(state), & &1.name) == ["Demo User", "Nova Kess", "Iris Vale"]
    assert Enum.all?(Demo.characters(state), & &1.is_admin)
    assert Enum.all?(Demo.characters(state), &(&1.refresh_token == "demo"))

    presences = Demo.presences(state)
    assert presences[9_000_003].ship_type_name == "Tengu"

    assert Demo.account_statistics(state).logins > 0
  end

  test "demo adds and removes account characters" do
    state = Demo.fixture()

    {{:ok, added}, state} = Demo.add_character(state)
    assert added.name == "Rook Mercer"
    assert state.character.id == added.id
    assert Enum.map(Demo.characters(state), & &1.name) |> Enum.member?("Rook Mercer")
    assert Enum.any?(Demo.members(state, Demo.default_mask(state).id), &(&1.id == added.id))

    {{:ok, removed}, state} = Demo.remove_character(state, added.id)
    assert removed.id == added.id
    refute Enum.any?(Demo.characters(state), &(&1.id == added.id))
    assert state.character.id == 1

    {{:ok, _}, state} = Demo.add_character(state)
    {{:error, :empty}, _state} = Demo.add_character(state)
  end

  test "demo charts, kill feeds and system info stay in memory" do
    state = Demo.fixture()
    jita = Enum.find(state.systems, &(&1.name == "Jita"))
    home = Enum.find(state.systems, &(&1.name == "J150321"))

    chart = Demo.chart_data(state, jita, "week")
    assert length(chart.labels) == 8
    assert Enum.any?(chart.jumps, &(&1 > 0))
    assert Enum.any?(chart.ship_kills, &(&1 > 0))

    wormhole = Demo.chart_data(state, home, "24h")
    assert wormhole.jumps == List.duplicate(0, 9)
    assert Enum.any?(wormhole.ship_kills, &(&1 > 0))

    kills = Demo.kill_stream(jita)
    assert length(kills) == 5
    assert Enum.all?(kills, &(&1.url =~ "zkillboard.com/system"))

    times = Enum.map(kills, & &1.time)
    assert match?([%DateTime{}, _, _, _, _], times)
    assert times == Enum.sort(times, {:desc, DateTime})

    diffs =
      times
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.map(fn [newer, older] -> DateTime.diff(newer, older, :second) end)

    assert diffs == [2460, 2460, 2460, 2460]

    assert {:ok, %{region: "The Forge", constellation: "Kimotoro"}} = Demo.system_info(jita)
    assert {:error, :wormhole} = Demo.system_info(home)
  end

  test "demo keeps view positions so a relayout survives a reread" do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)

    positions = Map.new(systems, &{&1.id, %{x: &1.x + 12.0, y: &1.y + 24.0}})
    {{:ok, _}, state} = Demo.put_view_positions(state, map, positions)

    relocated = Demo.list_chain_systems(state, map, false)

    assert Enum.map(relocated, & &1.x) == Enum.map(systems, &(&1.x + 12.0))
    assert Enum.map(relocated, & &1.y) == Enum.map(systems, &(&1.y + 24.0))
  end

  test "demo drops stored positions when the chain gains a system" do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)

    positions = Map.new(systems, &{&1.id, %{x: 0.0, y: 0.0}})
    {{:ok, _}, state} = Demo.put_view_positions(state, map, positions)
    state = %{state | systems: state.systems ++ [%{hd(systems) | id: 9_999}]}

    reread = Demo.list_chain_systems(state, map, true)

    refute Enum.all?(reread, &(&1.x == 0.0 and &1.y == 0.0))
  end

  test "demo branding selects an account corporation" do
    state = Demo.fixture()

    assert %{
             corporation_id: 98_500_001,
             name: "Demo Corporation",
             image_url: "/images/alliance-default.png"
           } = Demo.branding(state)

    corporation = hd(Demo.corporations(state))
    state = Demo.set_branding(state, corporation)

    assert %{corporation_id: 98_500_001, name: "Demo Corporation"} = Demo.branding(state)
    assert Demo.set_branding(state, nil).branding == nil
  end

  test "demo EVE-Scout entries build a view-only Thera overlay" do
    state = Demo.fixture()
    map = Enum.find(state.maps, &(&1.name == "Demo"))
    entries = Ztripwire.Demo.EVEScout.entries()
    chain = Demo.list_chain_systems(state, map, true)

    overlay = Ztripwire.EVEScout.overlay(entries, chain)

    assert [%{solar_system_id: 31_000_005, name: "Thera"}] = overlay.systems
    assert length(overlay.connections) == 4
    assert Enum.all?(overlay.connections, &(&1.source == "eve-scout"))

    refute Enum.any?(Demo.list_systems(state, map.mask_id), &(&1.name == "Thera"))
    refute Enum.any?(state.connections, &(&1.source == "eve-scout"))
    refute Enum.any?(state.signatures, &(&1.source == "eve-scout"))
  end

  test "ensure_wormhole_signature adds one mirrored signature per target" do
    state = Demo.fixture()
    map = hd(Demo.list_maps_for_mask(state, Demo.default_mask(state).id))
    target = Enum.find(Demo.list_systems(state, map.mask_id), &(&1.name == "Jita"))

    request = %{code: "H900", sig_id: "ABC-123"}

    {{:ok, signature}, state} =
      Demo.ensure_wormhole_signature(state, target, request, state.character)

    assert signature.map_system_id == target.id
    assert signature.site_type == "wormhole"
    assert signature.type_name == "H900"
    assert signature.sig_id == "ABC-123"

    {{:ok, same}, state} =
      Demo.ensure_wormhole_signature(state, target, request, state.character)

    assert same.id == signature.id

    assert Enum.count(
             state.signatures,
             &(&1.map_system_id == target.id and &1.type_name == "H900")
           ) == 1
  end
end
