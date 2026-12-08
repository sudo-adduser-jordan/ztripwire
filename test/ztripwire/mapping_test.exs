defmodule Ztripwire.MappingTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.{Accounts, Mapping, Masks}
  alias Ztripwire.Mapping.SystemData
  alias Ztripwire.Repo

  setup do
    {:ok, mask} = Masks.create_mask(%{name: "Test Mask", kind: "personal"})
    {:ok, map} = Mapping.create_map(%{name: "Home", mask_id: mask.id})
    %{mask: mask, map: map}
  end

  test "clamp_pan/3 centers a chain horizontally and pins it to the top" do
    systems =
      for x <- [0.0, 500.0, 1000.0], y <- [100.0, 400.0] do
        %Mapping.MapSystem{x: x, y: y}
      end

    assert Mapping.clamp_pan(systems, 0.0, 0.0) == {-398.5625, 60.0}
    assert Mapping.clamp_pan(systems, -10_000.0, -10_000.0) == {-398.5625, 60.0}
    assert Mapping.clamp_pan(systems, 10_000.0, 10_000.0) == {-398.5625, 60.0}
    assert Mapping.clamp_pan([], 10_000.0, -10_000.0) == {10_000.0, -10_000.0}

    small = [%Mapping.MapSystem{x: 100.0, y: 100.0}]
    assert Mapping.clamp_pan(small, 999.0, 999.0) == {-798.5625, 60.0}
  end

  test "clamp_pan/3 keeps an overflowing chain inside the padded edges" do
    systems = [%Mapping.MapSystem{x: 0.0, y: 0.0}, %Mapping.MapSystem{x: 3000.0, y: 0.0}]

    assert Mapping.clamp_pan(systems, -10_000.0, 0.0) == {-40.0, -40.0}
    assert Mapping.clamp_pan(systems, 10_000.0, 0.0) == {1242.875, -40.0}
  end

  test "zoom_for_scale/1 caps the map scale between 50% and 200%" do
    assert Mapping.zoom_for_scale(200) == 1.024
    assert Mapping.zoom_for_scale(250) == 1.024
    assert Mapping.zoom_for_scale(50) == 0.256
    assert Mapping.zoom_for_scale(10) == 0.256
  end

  test "home_center/2 centers the home system horizontally" do
    assert Mapping.default_zoom() == 0.512
    assert Mapping.view_size() == {1953.125, 1367.1875}
    assert Mapping.view_size(1.6) == {625.0, 437.5}

    home = %Mapping.MapSystem{solar_system_id: 1, x: 460.0, y: 60.0}
    other = %Mapping.MapSystem{solar_system_id: 2, x: 1000.0, y: 220.0}
    map = %Mapping.Map{home_solar_system_id: 1}

    assert Mapping.home_center([home, other], map) == {-438.5625, 20.0}

    left = %Mapping.MapSystem{solar_system_id: 3, x: 0.0, y: 60.0}
    right = %Mapping.MapSystem{solar_system_id: 4, x: 1800.0, y: 60.0}
    wide_home = %{home | x: 900.0}

    assert Mapping.home_center([left, wide_home, right], map) == {1.4375, 20.0}
    assert Mapping.home_center([left, %{home | x: 0.0}, right], map) == {-898.5625, 20.0}

    assert Mapping.home_center([home, other], %Mapping.Map{home_solar_system_id: 99}) ==
             {-168.5625, 20.0}

    assert Mapping.home_center([], nil) == {0, 0}
  end

  test "home_center/3 keeps the top row pinned and centers home when zoomed in" do
    home = %Mapping.MapSystem{solar_system_id: 1, x: 900.0, y: 60.0}
    left = %Mapping.MapSystem{solar_system_id: 2, x: 0.0, y: 60.0}
    right = %Mapping.MapSystem{solar_system_id: 3, x: 1800.0, y: 300.0}
    map = %Mapping.Map{home_solar_system_id: 1}

    assert Mapping.home_center([left, home, right], map) == {1.4375, 20.0}
    assert Mapping.home_center([left, home, right], map, 1.6) == {665.5, 20.0}

    assert Mapping.clamp_pan([left, home, right], 10_000.0, 10_000.0, 1.6) ==
             {1371.0, 20.0}
  end

  test "converting a placeholder to an existing system merges it into that system", %{mask: mask} do
    {:ok, first} = Mapping.create_map(%{name: "First", mask_id: mask.id})
    {:ok, second} = Mapping.create_map(%{name: "Second", mask_id: mask.id})
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_888, name: "Merge"})

    {:ok, origin} =
      Mapping.add_system_to_map(first, %{solar_system_id: 31_000_881, name: "J500881"})

    {:ok, placeholder} = Mapping.add_unknown_system(first)

    {:ok, _, _} =
      Mapping.upsert_connection(first.mask_id, origin.id, placeholder.id, %{hole_type: "N770"})

    {:ok, _sig} =
      Mapping.create_signature(
        placeholder,
        %{sig_id: "AAA-881", kind: "signature", site_type: "unknown"},
        character
      )

    {:ok, target} =
      Mapping.add_system_to_map(second, %{solar_system_id: 31_000_882, name: "J500882"})

    assert {:ok, converted} =
             Mapping.convert_unknown_system(placeholder, %{
               solar_system_id: target.solar_system_id,
               name: target.name
             })

    assert converted.id == target.id
    assert Mapping.get_system(placeholder.id) == nil
    assert [moved] = Mapping.list_signatures(target.id)
    assert moved.sig_id == "AAA-881"

    assert %{hole_type: "N770"} =
             Mapping.connection_between(first.mask_id, origin.id, target.id)
  end

  test "map tabs in one mask share systems and signatures", %{mask: mask} do
    {:ok, first} = Mapping.create_map(%{name: "First", mask_id: mask.id})
    {:ok, second} = Mapping.create_map(%{name: "Second", mask_id: mask.id})
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_777, name: "Shared"})

    {:ok, system} =
      Mapping.add_system_to_map(first, %{solar_system_id: 31_000_777, name: "J500777"})

    {:ok, _sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "AAA-777", kind: "signature", site_type: "unknown"},
        character
      )

    assert [shared] = Enum.filter(Mapping.list_systems(second.mask_id), &(&1.id == system.id))
    assert Enum.map(Mapping.list_signatures(shared.id), & &1.sig_id) == ["AAA-777"]
    refute Map.has_key?(Mapping.view_positions(second), system.id)

    {:ok, same} =
      Mapping.add_system_to_map(second, %{solar_system_id: 31_000_777, name: "J500777"})

    assert same.id == system.id
    assert Map.has_key?(Mapping.view_positions(second), system.id)

    {:ok, other} =
      Mapping.add_system_to_map(second, %{solar_system_id: 31_000_778, name: "J500778"})

    assert Map.has_key?(Mapping.view_positions(second), other.id)
    refute Map.has_key?(Mapping.view_positions(first), other.id)
  end

  test "add_system_to_map/2 fills wormhole class, effect and statics", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J231710"})

    assert system.sys_class == "C4"
    assert system.effect == "Magnetar"
    assert system.statics == ["C247", "H900"]
  end

  test "add_system_to_map/2 keeps explicit system data", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_001_663,
        name: "J231710",
        sys_class: "C5",
        effect: "Pulsar",
        statics: ["ABC"]
      })

    assert system.sys_class == "C5"
    assert system.effect == "Pulsar"
    assert system.statics == ["ABC"]
  end

  test "update_system/2 bounds security and leaves the effect alone", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J231710"})

    assert system.effect == "Magnetar"

    assert {:error, changeset} = Mapping.update_system(system, %{security: 1.5})
    assert changeset.errors[:security]

    assert {:error, changeset} = Mapping.update_system(system, %{security: -1.5})
    assert changeset.errors[:security]

    {:ok, updated} = Mapping.update_system(system, %{security: -0.25})
    assert updated.security == -0.25
    assert updated.effect == "Magnetar"
  end

  test "add_system_to_map/2 leaves catalog systems untouched when asked", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(
        map,
        %{solar_system_id: 31_001_663, name: "J231710"},
        fill?: false
      )

    assert system.sys_class == nil
    assert system.effect == nil
    assert system.statics == []
  end

  test "add_system_to_map/2 ignores data for a mismatched name", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J150321"})

    assert system.sys_class == nil
    assert system.effect == nil
    assert system.statics == []
  end

  test "convert_unknown_system/2 fills wormhole system data", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)
    {:ok, unknown} = Mapping.add_unknown_system(map)

    {:ok, system} =
      Mapping.convert_unknown_system(unknown, %{solar_system_id: 31_001_663, name: "J231710"})

    assert system.sys_class == "C4"
    assert system.effect == "Magnetar"
    assert system.statics == ["C247", "H900"]
  end

  test "update_system/2 converts an unknown row and fills its data", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)
    {:ok, unknown} = Mapping.add_unknown_system(map)

    {:ok, system} =
      Mapping.update_system(unknown, %{
        solar_system_id: 31_001_663,
        name: "J231710",
        sys_class: nil,
        favorite: true
      })

    refute system.unknown
    assert system.solar_system_id == 31_001_663
    assert system.sys_class == "C4"
    assert system.effect == "Magnetar"
    assert system.statics == ["C247", "H900"]
    assert system.favorite
  end

  test "update_system/2 refills the system data when the solar id changes", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} = Mapping.add_system_to_map(map, %{solar_system_id: 1, name: "Home"})

    {:ok, updated} =
      Mapping.update_system(system, %{
        solar_system_id: 31_001_663,
        name: "J231710",
        sys_class: nil
      })

    assert updated.solar_system_id == 31_001_663
    assert updated.sys_class == "C4"
    assert updated.effect == "Magnetar"
    assert updated.statics == ["C247", "H900"]
  end

  test "update_system/2 keeps the stored system data for a plain rename", %{mask: mask} do
    [map | _] = Mapping.list_maps_for_mask(mask.id)

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J231710"})

    {:ok, updated} = Mapping.update_system(system, %{name: "J231711"})

    assert updated.name == "J231711"
    assert updated.effect == "Magnetar"
    assert updated.statics == ["C247", "H900"]
  end

  test "SystemData.backfill/1 fills existing rows and keeps explicit values", %{mask: mask} do
    legacy =
      Repo.insert!(%Mapping.MapSystem{
        mask_id: mask.id,
        solar_system_id: 31_001_663,
        name: "J231710"
      })

    overridden =
      Repo.insert!(%Mapping.MapSystem{
        mask_id: mask.id,
        solar_system_id: 31_002_580,
        name: "J000895",
        sys_class: "C5",
        effect: "Pulsar"
      })

    assert SystemData.backfill() >= 1

    filled = Repo.get!(Mapping.MapSystem, legacy.id)
    assert filled.sys_class == "C4"
    assert filled.effect == "Magnetar"
    assert filled.statics == ["C247", "H900"]

    kept = Repo.get!(Mapping.MapSystem, overridden.id)
    assert kept.sys_class == "C5"
    assert kept.effect == "Pulsar"
    assert kept.statics == ["C008", "Q003"]

    SystemData.backfill(true)

    refreshed = Repo.get!(Mapping.MapSystem, overridden.id)
    assert refreshed.sys_class == "C13"
    assert refreshed.effect == "Wolf Rayet"
  end

  test "a Jita system gets the welcome notes once", %{mask: mask} do
    {:ok, map} = Mapping.create_map(%{name: "Notes", mask_id: mask.id})

    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    assert [%{body: shortcuts}] = Mapping.list_comments(jita.id)
    assert shortcuts =~ "# Shortcuts"

    Mapping.ensure_welcome_notes(jita)
    assert length(Mapping.list_comments(jita.id)) == 1
  end

  test "seed_welcome_notes/0 backfills existing Jita systems", %{mask: mask} do
    {:ok, map} = Mapping.create_map(%{name: "Backfill", mask_id: mask.id})
    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})
    Enum.each(Mapping.list_comments(jita.id), &Mapping.delete_comment/1)

    assert Mapping.list_comments(jita.id) == []

    Mapping.seed_welcome_notes()

    assert [%{body: shortcuts}] = Mapping.list_comments(jita.id)
    assert shortcuts =~ "# Shortcuts"
  end

  test "refresh_welcome_shortcuts/0 rewrites stored shortcuts notes once", %{mask: mask} do
    {:ok, map} = Mapping.create_map(%{name: "Refresh", mask_id: mask.id})
    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})
    [shortcuts | _] = Mapping.list_comments(jita.id)
    {:ok, _} = Mapping.update_comment(shortcuts, %{body: "# Shortcuts\n\n- stale"})

    Mapping.refresh_welcome_shortcuts()

    assert [%{body: body}] = Mapping.list_comments(jita.id)
    assert body =~ "<kbd>Escape</kbd> — toggle settings"
    assert body =~ "<kbd>Ctrl</kbd> + <kbd>V</kbd> — paste scans"
    refute body =~ "stale"

    Mapping.ensure_welcome_notes(jita)
    assert length(Mapping.list_comments(jita.id)) == 1
  end

  test "character stat counters track signature and comment lifecycles", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_001, name: "Stat Tracker"})
    {:ok, map} = Mapping.create_map(%{name: "Stats", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_099, name: "J999999"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "AAA-111", kind: "signature", site_type: "wormhole"},
        character
      )

    {:ok, _} = Mapping.update_signature(sig, %{type_name: "Unstable Wormhole (K162)"}, character)

    {:ok, plain} =
      Mapping.create_signature(
        system,
        %{sig_id: "BBB-222", kind: "signature", site_type: "combat"},
        character
      )

    {:ok, _} = Mapping.delete_signature(sig, character)
    {:ok, _} = Mapping.delete_signature(plain, character)

    {:ok, comment} = Mapping.create_comment(system, %{body: "hello"}, character)
    assert comment.mask_id == system.mask_id
    {:ok, _} = Mapping.move_comment(comment, system.id, character)
    {:ok, _} = Mapping.delete_comment(Mapping.get_comment!(comment.id), character)

    stats = Mapping.character_statistics(character)

    assert stats.signatures_added == 2
    assert stats.signatures_updated == 1
    assert stats.signatures_deleted == 2
    assert stats.wormholes_added == 1
    assert stats.wormholes_updated == 1
    assert stats.wormholes_deleted == 1
    assert stats.comments_added == 1
    assert stats.comments_updated == 1
    assert stats.comments_deleted == 1
  end

  test "account_statistics/1 sums only characters sharing the owner hash" do
    first_login = ~U[2026-01-01 10:00:00Z]
    last_login = ~U[2026-02-01 10:00:00Z]

    {:ok, main} =
      Accounts.upsert_character(%{
        eve_id: 99_020,
        name: "Stats Main",
        owner_hash: "stats-account",
        last_login_at: first_login
      })

    {:ok, alt} =
      Accounts.upsert_character(%{
        eve_id: 99_021,
        name: "Stats Alt",
        owner_hash: "stats-account",
        last_login_at: last_login
      })

    {:ok, other} =
      Accounts.upsert_character(%{
        eve_id: 99_022,
        name: "Other Account",
        owner_hash: "other-account"
      })

    Accounts.bump_stats(main, signatures_added: 2, systems_visited: 1, login_count: 1)
    Accounts.bump_stats(alt, signatures_added: 3, comments_added: 1, login_count: 2)
    Accounts.bump_stats(other, signatures_added: 10, login_count: 5)

    stats = Mapping.account_statistics(main)

    assert stats.signatures_added == 5
    assert stats.comments_added == 1
    assert stats.systems_visited == 1
    assert stats.logins == 3
    assert stats.last_login == last_login

    assert Mapping.account_statistics(other).signatures_added == 10
    assert Mapping.account_statistics(nil).signatures_added == 0
  end

  test "update_comment/3 rewrites the body and counts the edit", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_003, name: "Note Editor"})
    {:ok, map} = Mapping.create_map(%{name: "Edit", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_098, name: "J999998"})

    {:ok, comment} = Mapping.create_comment(system, %{body: "draft"}, character)

    assert {:ok, updated} = Mapping.update_comment(comment, %{body: "final"}, character)
    assert updated.body == "final"
    assert updated.map_system_id == system.id
    assert Mapping.character_statistics(character).comments_updated == 1
    assert {:error, _} = Mapping.update_comment(updated, %{body: ""}, character)
  end

  test "sync_connection_life/1 rewrites matching wormhole signature expiry" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_010, name: "Life Sync"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Life", mask_id: mask.id})

    {:ok, from} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_101, name: "J100101"})

    {:ok, to} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_102, name: "J100102"})

    {:ok, sig} =
      Mapping.create_signature(
        from,
        %{
          sig_id: "XYZ-999",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (B274)"
        },
        character
      )

    {:ok, conn, _new?} =
      Mapping.upsert_connection(map.mask_id, from.id, to.id, %{hole_type: "B274"})

    {:ok, conn} = Mapping.update_connection(conn, %{time_status: "critical"})
    before_critical = DateTime.utc_now()
    :ok = Mapping.sync_connection_life(conn)

    assert DateTime.diff(Mapping.get_signature!(sig.id).expires_at, before_critical, :second) in 14_399..14_410

    {:ok, conn} = Mapping.update_connection(conn, %{time_status: "<1h"})
    before_eol = DateTime.utc_now()
    :ok = Mapping.sync_connection_life(conn)

    assert DateTime.diff(Mapping.get_signature!(sig.id).expires_at, before_eol, :second) in 3_599..3_610

    {:ok, conn} = Mapping.update_connection(conn, %{time_status: "stable"})
    :ok = Mapping.sync_connection_life(conn)

    assert DateTime.diff(
             Mapping.get_signature!(sig.id).expires_at,
             Mapping.get_signature!(sig.id).inserted_at,
             :second
           ) == 259_200
  end

  test "sync_connection_life/1 ignores signatures whose code does not match" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_011, name: "Life Noop"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Life", mask_id: mask.id})

    {:ok, from} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_111, name: "J100111"})

    {:ok, to} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_112, name: "J100112"})

    {:ok, sig} =
      Mapping.create_signature(
        from,
        %{
          sig_id: "XYZ-998",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (K162)"
        },
        character
      )

    {:ok, conn, _new?} =
      Mapping.upsert_connection(map.mask_id, from.id, to.id, %{hole_type: "B274"})

    original = Mapping.get_signature!(sig.id).expires_at

    {:ok, conn} = Mapping.update_connection(conn, %{time_status: "critical"})
    :ok = Mapping.sync_connection_life(conn)

    assert Mapping.get_signature!(sig.id).expires_at == original
  end

  test "sync_signature_to_connections/4 adopts a blank or previous hole code" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_020, name: "Hole Sync"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Sync", mask_id: mask.id})

    {:ok, a} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_201, name: "J100201"})

    {:ok, b} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_202, name: "J100202"})

    {:ok, conn, _new?} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{})
    assert conn.hole_type in [nil, ""]

    :ok = Mapping.sync_signature_to_connections(map, a, nil, "B274")
    assert Mapping.get_connection!(conn.id).hole_type == "B274"

    :ok = Mapping.sync_signature_to_connections(map, a, "B274", "N110")
    assert Mapping.get_connection!(conn.id).hole_type == "N110"

    {:ok, c} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_203, name: "J100203"})

    {:ok, other, _new?} =
      Mapping.upsert_connection(map.mask_id, a.id, c.id, %{hole_type: "K162"})

    :ok = Mapping.sync_signature_to_connections(map, a, nil, "B274")
    assert Mapping.get_connection!(other.id).hole_type == "K162"
  end

  test "sync_signature_to_connections/4 leaves a gate link alone" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_021, name: "Gate Sync"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Gate", mask_id: mask.id})

    {:ok, a} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, b} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_144, name: "Perimeter"})

    {:ok, conn, _new?} =
      Mapping.upsert_connection(map.mask_id, a.id, b.id, %{
        hole_type: "GATE",
        source: "gate",
        jumps: 1
      })

    :ok = Mapping.sync_signature_to_connections(map, a, nil, "B274")

    connection = Mapping.get_connection!(conn.id)
    assert Mapping.gate_connection?(connection)
    assert connection.hole_type == "GATE"
  end

  test "prune_expired_signatures/1 never removes gate signatures" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_022, name: "Gate Prune"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Gate Prune", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, gate} =
      Mapping.create_signature(system, %{sig_id: "GATE-1", site_type: "gate"}, character)

    past =
      DateTime.utc_now()
      |> DateTime.add(-3600, :second)
      |> DateTime.truncate(:second)

    {:ok, _} = Repo.update(Ecto.Changeset.change(gate, expires_at: past))

    assert {:ok, 0} = Mapping.prune_expired_signatures()
    assert Repo.get(Ztripwire.Mapping.Signature, gate.id)
  end

  test "deleting a gate signature removes its gate connection" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_023, name: "Gate Delete"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Gate Delete", mask_id: mask.id})

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, perimeter} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_144, name: "Perimeter"})

    {:ok, _connection, _new?} =
      Mapping.upsert_connection(mask.id, jita.id, perimeter.id, %{
        hole_type: "GATE",
        source: "gate",
        jumps: 1
      })

    {:ok, gate} =
      Mapping.create_signature(
        jita,
        %{sig_id: "GATE-1", site_type: "gate", type_name: "Perimeter"},
        character
      )

    assert {:ok, _} = Mapping.delete_signature(gate, character)
    refute Mapping.connection_between(mask.id, jita.id, perimeter.id)
  end

  test "a gate-linked system stays reachable from the map home", %{mask: mask, map: map} do
    {:ok, jita} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, perimeter} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_144, name: "Perimeter"})

    {:ok, _connection, _new?} =
      Mapping.upsert_connection(mask.id, jita.id, perimeter.id, %{
        hole_type: "GATE",
        source: "gate",
        jumps: 1
      })

    {:ok, _map} = Mapping.update_map(map, %{home_solar_system_id: 30_000_142})

    assert {0, 0, 0} = Mapping.sync_map_after_signature_change(jita, [])
    assert Mapping.get_system!(perimeter.id).hidden_at == nil
  end

  test "a detached system with a signature stays visible without a connection to home", %{
    map: map
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_098, name: "Detached Scan"})

    {:ok, home} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_999, name: "J100999"})

    {:ok, detached} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_001_385,
        name: "Rancer",
        detached: true
      })

    {:ok, _} =
      Mapping.create_signature(
        detached,
        %{sig_id: "RAN-001", site_type: "unknown"},
        character
      )

    {:ok, _map} = Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id})

    assert Enum.any?(Mapping.list_chain_systems(map, false), &(&1.id == detached.id))

    assert {0, 0, 0} = Mapping.sync_map_after_signature_change(detached, [])
    assert Mapping.get_system!(detached.id).hidden_at == nil
  end

  test "a detached system with no content is pruned from the chain", %{map: map} do
    {:ok, home} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_998, name: "J100998"})

    {:ok, stale} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_001_384,
        name: "Rancer",
        detached: true
      })

    {:ok, _map} = Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id})

    assert %{stale: 1} = Mapping.reconcile_mask(map.mask_id)
    assert Mapping.get_system(stale.id) == nil
  end

  test "list_system_stats/1 returns activity keyed by system id" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_030, name: "Stat Map"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Stats", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_301, name: "J100301"})

    {:ok, _} = Mapping.upsert_system_stat(system, %{jumps: 12, kills: 3, visits: 0})

    stats = Mapping.list_system_stats(map.mask_id)
    assert stats[system.id].jumps == 12
    assert stats[system.id].kills == 3
  end

  test "bucket_activity/4 sums hourly history into chart buckets" do
    now = ~N[2026-01-02 00:00:00]

    rows = [
      %Ztripwire.Mapping.SystemActivity{
        recorded_at: ~N[2026-01-01 12:00:00],
        ship_jumps: 3,
        ship_kills: 1,
        pod_kills: 0,
        npc_kills: 2
      },
      %Ztripwire.Mapping.SystemActivity{
        recorded_at: ~N[2026-01-01 23:00:00],
        ship_jumps: 5,
        ship_kills: 2,
        pod_kills: 1,
        npc_kills: 4
      }
    ]

    {jumps, ships, pods, npcs} = Mapping.bucket_activity(rows, now, 3, 12)

    assert jumps == [0, 3, 5]
    assert ships == [0, 1, 2]
    assert pods == [0, 0, 1]
    assert npcs == [0, 2, 4]
  end

  test "record_system_activity/1 is idempotent for the same hour" do
    attrs = %{
      solar_system_id: 30_000_142,
      recorded_at: ~N[2026-01-01 12:00:00],
      ship_jumps: 4,
      ship_kills: 1,
      pod_kills: 0,
      npc_kills: 2
    }

    assert {:ok, _} = Mapping.record_system_activity(attrs)
    assert {:ok, _} = Mapping.record_system_activity(%{attrs | ship_jumps: 9})

    assert [row] = Mapping.list_system_activity(30_000_142, ~N[2026-01-01 00:00:00])
    assert row.ship_jumps == 4
  end

  test "upsert_signatures counts pasted signatures and wormholes", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_002, name: "Paste Tracker"})
    {:ok, map} = Mapping.create_map(%{name: "Paste", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_098, name: "J999998"})

    entries = [
      %{
        sig_id: "CCC-333",
        kind: :signature,
        category: :wormhole,
        name: nil,
        wormhole_type: "K162"
      },
      %{sig_id: "DDD-444", kind: :signature, category: :combat, name: "Site", wormhole_type: nil}
    ]

    assert {2, 0} = Mapping.upsert_signatures(system, entries, character)
    assert {0, 0} = Mapping.upsert_signatures(system, entries, character)

    stats = Mapping.character_statistics(character)

    assert stats.signatures_added == 2
    assert stats.signatures_updated == 0
    assert stats.wormholes_added == 1
    assert stats.wormholes_updated == 0
  end

  test "a pasted wormhole never loses its identified type or life", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_003, name: "Paste Guard"})
    {:ok, map} = Mapping.create_map(%{name: "Guard", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_097, name: "J999997"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (K162)",
          life_length: 86_400
        },
        character
      )

    expired_at = DateTime.add(DateTime.utc_now(), -3600, :second) |> DateTime.truncate(:second)
    {:ok, sig} = Mapping.update_signature(sig, %{expires_at: expired_at}, character)

    parsed = Ztripwire.Signatures.parse_paste("ABC-123\tCosmic Signature\tWormhole\t\t100%")

    assert {0, 0} = Mapping.upsert_signatures(system, parsed, character)

    reloaded = Mapping.get_signature!(sig.id)
    assert reloaded.type_name == "Unstable Wormhole (K162)"
    assert reloaded.life_length == 86_400
    assert NaiveDateTime.compare(reloaded.expires_at, DateTime.to_naive(expired_at)) == :eq
  end

  test "a non-wormhole can become a wormhole without losing its age", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_004, name: "Paste Promote"})
    {:ok, map} = Mapping.create_map(%{name: "Promote", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_096, name: "J999996"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-124", site_type: "unknown"},
        character
      )

    parsed = Ztripwire.Signatures.parse_paste("ABC-124\tCosmic Signature\tWormhole\t\t100%")

    assert {0, 1} = Mapping.upsert_signatures(system, parsed, character)

    reloaded = Mapping.get_signature!(sig.id)
    assert reloaded.site_type == "wormhole"
    assert NaiveDateTime.compare(reloaded.inserted_at, sig.inserted_at) == :eq

    stats = Mapping.character_statistics(character)
    assert stats.wormholes_updated == 1
    assert stats.signatures_updated == 1
  end

  test "delete_map_full/1 removes systems, connections, and signatures", %{mask: mask} do
    [map] = Mapping.list_maps_for_mask(mask.id)
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_099, name: "Delete Map"})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_099, name: "J999999"})

    {:ok, _sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "AAA-999", kind: "signature", site_type: "unknown"},
        character
      )

    assert Mapping.list_signatures(system.id) != []

    {:ok, deleted} = Mapping.delete_map_full(map)

    assert Mapping.list_maps_for_mask(mask.id) == []
    assert Mapping.list_systems(deleted.mask_id) == []
    assert Mapping.list_connections(deleted.mask_id) == []
    assert Mapping.list_signatures(system.id) == []
  end

  test "sync_map_after_signature_change/2 drops connections whose wormhole signature is gone", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_101, name: "Map Sync"})
    {:ok, map} = Mapping.create_map(%{name: "Sync", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_501, name: "J500001"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_502, name: "J500002"})
    {:ok, _c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_503, name: "J500003"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "N770"})

    {:ok, _} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-001",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    deleted = Enum.filter(Mapping.list_signatures(a.id), &(&1.sig_id == "AAA-001"))
    Enum.each(deleted, &Mapping.delete_signature/1)

    assert {1, 0, 2} = Mapping.sync_map_after_signature_change(a, deleted)

    assert Mapping.connection_between(map.mask_id, a.id, b.id) == nil
    assert length(Mapping.list_systems(map.mask_id)) == 3
    assert Enum.map(Mapping.list_visible_systems(map.mask_id), & &1.name) == ["J500003"]
  end

  test "sync_map_after_signature_change/2 hides chains detached from the home system", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_106, name: "Detached"})
    {:ok, map} = Mapping.create_map(%{name: "Detached", mask_id: mask.id})

    {:ok, home} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_531, name: "J500031"})
    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_532, name: "J500032"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_533, name: "J500033"})

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, a.id, %{hole_type: "N770"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "B274"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-777",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _deleted} = Mapping.delete_signature(sig, character)
    assert {1, 0, 2} = Mapping.sync_map_after_signature_change(a, [sig])

    assert Enum.map(Mapping.list_visible_systems(map.mask_id), & &1.name) == ["J500031"]
    assert is_nil(Mapping.get_system!(home.id).hidden_at)

    assert Enum.map(Mapping.list_chain_systems(map, true), & &1.name) |> Enum.sort() ==
             ["J500031", "J500032", "J500033"]
  end

  test "delete_signature/2 removes the paired wormhole signature on the other system", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_107, name: "Paired"})
    {:ok, map} = Mapping.create_map(%{name: "Paired", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_541, name: "J500041"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_542, name: "J500042"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "N770"})

    {:ok, sig_a} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-401",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _sig_b} =
      Mapping.create_signature(
        b,
        %{
          sig_id: "BBB-402",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    assert {:ok, _} = Mapping.delete_signature(sig_a, character)
    assert Mapping.list_signatures(a.id) == []
    assert Mapping.list_signatures(b.id) == []
  end

  test "delete_signature/2 handles several connections with the same code", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_109, name: "Several"})
    {:ok, map} = Mapping.create_map(%{name: "Several", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_561, name: "J500061"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_562, name: "J500062"})
    {:ok, c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_563, name: "J500063"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "F216"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, c.id, %{hole_type: "F216"})

    attrs = %{site_type: "wormhole", type_name: "Unstable Wormhole (F216)"}

    {:ok, sig_a} =
      Mapping.create_signature(a, Map.put(attrs, :sig_id, "AAA-561"), character)

    {:ok, _sig_b} =
      Mapping.create_signature(b, Map.put(attrs, :sig_id, "BBB-562"), character)

    {:ok, _sig_c} =
      Mapping.create_signature(c, Map.put(attrs, :sig_id, "CCC-563"), character)

    assert {:ok, _} = Mapping.delete_signature(sig_a, character)
    assert Mapping.list_signatures(a.id) == []
  end

  test "deleting an unknown wormhole signature drops its untyped connection", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_110, name: "Untyped"})
    {:ok, map} = Mapping.create_map(%{name: "Untyped", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_581, name: "J500081"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_582, name: "J500082"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{source: "tripwire"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{sig_id: "AAA-581", site_type: "wormhole", type_name: nil},
        character
      )

    {:ok, _} = Mapping.delete_signature(sig, character)
    Mapping.sync_map_after_signature_change(a, [sig])

    assert is_nil(Mapping.connection_between(map.mask_id, a.id, b.id))
  end

  test "deleting an unknown placeholder wormhole signature drops its placeholder connection", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_111, name: "Placeholder"})
    {:ok, map} = Mapping.create_map(%{name: "Placeholder", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_591, name: "J500091"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_592, name: "J500092"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "????"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{sig_id: "AAA-591", site_type: "wormhole", type_name: "????"},
        character
      )

    {:ok, _} = Mapping.delete_signature(sig, character)
    Mapping.sync_map_after_signature_change(a, [sig])

    assert is_nil(Mapping.connection_between(map.mask_id, a.id, b.id))
  end

  test "sync_map_after_signature_change/2 prunes unbacked Tripwire connections", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_112, name: "Prune"})
    {:ok, map} = Mapping.create_map(%{name: "Prune", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_601, name: "J500101"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_602, name: "J500102"})
    {:ok, c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_603, name: "J500103"})

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, a.id, b.id, %{
        hole_type: "F216",
        source: "tripwire"
      })

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, a.id, c.id, %{
        hole_type: "N968",
        source: "tripwire"
      })

    {:ok, _sig} =
      Mapping.create_signature(
        a,
        %{sig_id: "AAA-601", site_type: "wormhole", type_name: "Unstable Wormhole (F216)"},
        character
      )

    Mapping.sync_map_after_signature_change(a, [])

    assert Mapping.connection_between(map.mask_id, a.id, b.id)
    assert is_nil(Mapping.connection_between(map.mask_id, a.id, c.id))
  end

  test "auto_link_wormholes/2 keeps an existing real connection for the same code", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_110, name: "No Loop"})
    {:ok, map} = Mapping.create_map(%{name: "No Loop", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_571, name: "J500071"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_572, name: "J500072"})
    {:ok, c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_573, name: "J500073"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "F216"})

    attrs = %{site_type: "wormhole", type_name: "Unstable Wormhole (F216)"}

    {:ok, _sig_a} =
      Mapping.create_signature(a, Map.put(attrs, :sig_id, "AAA-571"), character)

    {:ok, _sig_c} =
      Mapping.create_signature(c, Map.put(attrs, :sig_id, "CCC-573"), character)

    Mapping.auto_link_wormholes(a)

    assert Mapping.connection_between(map.mask_id, a.id, b.id)
    assert is_nil(Mapping.connection_between(map.mask_id, a.id, c.id))
    assert length(Mapping.list_connections(map.mask_id)) == 1
  end

  test "ensure_unknown_nodes/1 creates an empty node for an unmapped wormhole", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_108, name: "Unknowns"})
    {:ok, map} = Mapping.create_map(%{name: "Unknowns", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_551, name: "J500051"})

    {:ok, _sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-551",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    assert 1 = Mapping.ensure_unknown_nodes(a)
    assert 0 = Mapping.ensure_unknown_nodes(a)

    assert [%{id: a_id}, placeholder] = Mapping.list_systems(map.mask_id)
    assert a_id == a.id
    assert placeholder.unknown
    assert placeholder.name == "unknown"
    assert placeholder.solar_system_id == 0
    assert is_nil(placeholder.sys_class)
    assert is_nil(Ztripwire.Systems.display_class(placeholder))

    assert [conn] = Mapping.list_connections(map.mask_id)
    assert conn.hole_type == "N770"
    assert conn.from_system_id in [a.id, placeholder.id]
    assert conn.to_system_id in [a.id, placeholder.id]
    refute conn.from_system_id == conn.to_system_id
  end

  test "ensure_unknown_nodes/1 creates an untyped placeholder per untyped wormhole", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_111, name: "Untyped"})
    {:ok, map} = Mapping.create_map(%{name: "Untyped", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_555, name: "J500055"})

    {:ok, _sig} =
      Mapping.create_signature(
        a,
        %{sig_id: "AAA-555", kind: "signature", site_type: "wormhole"},
        character
      )

    assert 1 = Mapping.ensure_unknown_nodes(a)
    assert 0 = Mapping.ensure_unknown_nodes(a)

    assert [conn] = Mapping.list_connections(map.mask_id)
    assert conn.hole_type in [nil, ""]
    assert Enum.any?(Mapping.list_systems(map.mask_id), & &1.unknown)

    {:ok, _sig} =
      Mapping.create_signature(
        a,
        %{sig_id: "BBB-555", kind: "signature", site_type: "wormhole"},
        character
      )

    assert 1 = Mapping.ensure_unknown_nodes(a)
    assert 2 = Enum.count(Mapping.list_systems(map.mask_id), & &1.unknown)
  end

  test "delete_unlinked_unknowns/1 drops placeholders without a connection", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_109, name: "Cleanup"})
    {:ok, map} = Mapping.create_map(%{name: "Cleanup", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_552, name: "J500052"})

    {:ok, _sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-552",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    assert 1 = Mapping.ensure_unknown_nodes(a)
    [conn] = Mapping.list_connections(map.mask_id)

    {:ok, _} = Mapping.delete_connection(conn)
    assert :ok = Mapping.delete_unlinked_unknowns(map.mask_id)

    assert Enum.map(Mapping.list_systems(map.mask_id), & &1.name) == ["J500052"]
  end

  test "auto_link_wormholes/2 reuses the placeholder connection for a real target", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_110, name: "Reuse"})
    {:ok, map} = Mapping.create_map(%{name: "Reuse", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_553, name: "J500053"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_554, name: "J500054"})

    {:ok, _sig_a} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-553",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    assert 1 = Mapping.ensure_unknown_nodes(a)
    [placeholder] = Enum.filter(Mapping.list_systems(map.mask_id), & &1.unknown)

    {:ok, _sig_b} =
      Mapping.create_signature(
        b,
        %{
          sig_id: "BBB-554",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    Mapping.sync_map_after_signature_change(a, [])

    assert Mapping.get_system(placeholder.id) == nil

    assert %Mapping.MapConnection{hole_type: "N770"} =
             Mapping.connection_between(map.mask_id, a.id, b.id)

    assert length(Mapping.list_connections(map.mask_id)) == 1
  end

  test "reconnecting a detached chain reveals its unknown placeholders", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_201, name: "Reconnect"})
    {:ok, map} = Mapping.create_map(%{name: "Reconnect", mask_id: mask.id})

    {:ok, home} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_701, name: "J500701"})
    {:ok, hub} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_702, name: "J500702"})

    {:ok, _} =
      Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id, home_name: home.name})

    for {sig_id, type_name} <- [{"AAA-701", "C247"}, {"BBB-702", "????"}, {"CCC-703", nil}] do
      {:ok, _} =
        Mapping.create_signature(
          hub,
          %{sig_id: sig_id, site_type: "wormhole", type_name: type_name},
          character
        )
    end

    assert {0, 0, 4} = Mapping.sync_map_after_signature_change(hub, [])
    assert Enum.filter(Mapping.list_visible_systems(map.mask_id), & &1.unknown) == []

    {:ok, _} =
      Mapping.create_signature(
        home,
        %{sig_id: "DDD-704", site_type: "wormhole", type_name: "C247"},
        character
      )

    assert {0, 1, 0} = Mapping.sync_map_after_signature_change(home, [])

    unknowns = Enum.filter(Mapping.list_visible_systems(map.mask_id), & &1.unknown)
    assert length(unknowns) == 2
    assert Enum.all?(unknowns, &is_nil(&1.hidden_at))

    assert %Mapping.MapConnection{hole_type: "C247"} =
             Mapping.connection_between(map.mask_id, home.id, hub.id)

    connections = Mapping.list_connections(map.mask_id)
    assert length(connections) == 3
    assert Enum.sort(Enum.map(connections, &(&1.hole_type || ""))) == ["", "????", "C247"]
    assert length(Mapping.list_chain_systems(map, false)) == 4
  end

  test "an unlabelled wormhole paired with a known system needs no placeholder", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_202, name: "Paired"})
    {:ok, map} = Mapping.create_map(%{name: "Paired", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_721, name: "J500721"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_722, name: "J500722"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id)

    for system <- [a, b] do
      {:ok, _} =
        Mapping.create_signature(
          system,
          %{sig_id: "OXX-600", site_type: "wormhole"},
          character
        )
    end

    assert 0 = Mapping.ensure_unknown_nodes(a)
    assert Enum.filter(Mapping.list_systems(map.mask_id), & &1.unknown) == []
    assert length(Mapping.list_connections(map.mask_id)) == 1
  end

  test "deleting one unlabelled wormhole drops one placeholder and keeps known links", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_203, name: "Untyped Delete"})
    {:ok, map} = Mapping.create_map(%{name: "Untyped Delete", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_731, name: "J500731"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_732, name: "J500732"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id)

    {:ok, sig_a} =
      Mapping.create_signature(
        a,
        %{sig_id: "AAA-731", site_type: "wormhole"},
        character
      )

    {:ok, _sig_b} =
      Mapping.create_signature(
        a,
        %{sig_id: "BBB-732", site_type: "wormhole"},
        character
      )

    assert 2 = Mapping.ensure_unknown_nodes(a)
    assert length(Enum.filter(Mapping.list_systems(map.mask_id), & &1.unknown)) == 2

    {:ok, _} = Mapping.delete_signature(sig_a, character)
    Mapping.sync_map_after_signature_change(a, [sig_a])

    assert Mapping.connection_between(map.mask_id, a.id, b.id)
    assert length(Enum.filter(Mapping.list_systems(map.mask_id), & &1.unknown)) == 1
    assert length(Mapping.list_connections(map.mask_id)) == 2
  end

  test "reconcile_mask/1 unhides systems reachable from home", %{mask: mask} do
    {:ok, map} = Mapping.create_map(%{name: "Reconcile", mask_id: mask.id})

    {:ok, home} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_741, name: "J500741"})
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_742, name: "J500742"})

    {:ok, _} =
      Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id, home_name: home.name})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id, %{hole_type: "N770"})

    {:ok, _} =
      Mapping.update_system(child, %{hidden_at: DateTime.utc_now() |> DateTime.truncate(:second)})

    assert %{unhidden: 1, pruned: 0} = Mapping.reconcile_mask(mask.id)
    assert is_nil(Mapping.get_system!(child.id).hidden_at)
    assert is_nil(Mapping.get_system!(home.id).hidden_at)
  end

  test "reconcile_mask/1 drops duplicate placeholders for a linked code", %{mask: mask} do
    {:ok, map} = Mapping.create_map(%{name: "Duplicate", mask_id: mask.id})

    {:ok, home} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_751, name: "J500751"})
    {:ok, hub} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_752, name: "J500752"})
    {:ok, placeholder} = Mapping.add_unknown_system(map)

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, hub.id, %{hole_type: "C247"})

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, hub.id, placeholder.id, %{hole_type: "C247"})

    assert %{pruned: 1} = Mapping.reconcile_mask(mask.id)
    assert is_nil(Mapping.get_system(placeholder.id))
    assert length(Mapping.list_connections(map.mask_id)) == 1
  end

  test "tree_layout/5 roots detached chains at level 0 beside the home tree" do
    systems = Enum.map(1..6, &%Mapping.MapSystem{id: &1})

    connections = [
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 2}},
      {nil, %Mapping.MapSystem{id: 3}, %Mapping.MapSystem{id: 4}}
    ]

    positions = Mapping.tree_layout(systems, connections, "down", 1.0, root_id: 1)

    assert positions[1].y == 60.0
    assert positions[2].y == 220.0
    assert positions[3].y == 60.0
    assert positions[4].y == 220.0
    assert positions[5].y == 60.0
    assert positions[6].y == 60.0

    xs = Enum.map([1, 3, 5, 6], &positions[&1].x)
    assert xs == Enum.uniq(xs)
    assert positions[3].x > positions[1].x
  end

  test "tree_layout/5 keeps one root per connected component without a home root" do
    systems = Enum.map(1..4, &%Mapping.MapSystem{id: &1})

    connections = [
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 2}},
      {nil, %Mapping.MapSystem{id: 3}, %Mapping.MapSystem{id: 2}}
    ]

    positions = Mapping.tree_layout(systems, connections, "down", 1.0)

    assert positions[1].y == 60.0
    assert positions[2].y == 220.0
    assert positions[3].y == 380.0
    assert positions[4].y == 60.0
    assert Enum.count(positions, fn {_id, %{y: y}} -> y == 60.0 end) == 2
  end

  test "list_chain_systems/2 renders only the home component unless told to show all", %{
    mask: mask
  } do
    {:ok, map} = Mapping.create_map(%{name: "Home Component", mask_id: mask.id})

    {:ok, home} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_541, name: "J500041"})
    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_542, name: "J500042"})

    {:ok, _orphan} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_543, name: "J500043"})

    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, a.id, %{})

    assert Enum.map(Mapping.list_chain_systems(map, false), & &1.name) == ["J500041", "J500042"]

    assert Enum.map(Mapping.list_chain_systems(map, true), & &1.name) ==
             ["J500041", "J500042", "J500043"]
  end

  test "list_chain_systems/2 includes hidden systems only when told to show all", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_105, name: "Show All"})
    {:ok, map} = Mapping.create_map(%{name: "Show All", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_521, name: "J500021"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_522, name: "J500022"})
    {:ok, c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_523, name: "J500023"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "N770"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-003",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _deleted} = Mapping.delete_signature(sig, character)
    assert {1, 0, 2} = Mapping.sync_map_after_signature_change(a, [sig])
    assert Enum.map(Mapping.list_visible_systems(map.mask_id), & &1.name) == ["J500023"]
    assert Enum.map(Mapping.list_chain_systems(map, false), & &1.name) == ["J500023"]

    assert Enum.map(Mapping.list_chain_systems(map, true), & &1.name) |> Enum.sort() ==
             ["J500021", "J500022", "J500023"]

    assert c.id in Enum.map(Mapping.list_chain_systems(map, true), & &1.id)
  end

  test "cycle_connection_ids/2 returns the edge that closes a loop" do
    connections = [
      {%Mapping.MapConnection{id: 1}, %Mapping.MapSystem{id: 10}, %Mapping.MapSystem{id: 11}},
      {%Mapping.MapConnection{id: 2}, %Mapping.MapSystem{id: 11}, %Mapping.MapSystem{id: 12}},
      {%Mapping.MapConnection{id: 3}, %Mapping.MapSystem{id: 10}, %Mapping.MapSystem{id: 12}}
    ]

    assert Mapping.cycle_connection_ids(connections, 10) == MapSet.new([3])
    assert Mapping.cycle_connection_ids(connections) == MapSet.new([3])
    assert Mapping.cycle_connection_ids(Enum.take(connections, 2), 10) == MapSet.new()
  end

  test "drawn_connections/1 drops the edge that closes a loop" do
    connections = [
      {%Mapping.MapConnection{id: 1}, %Mapping.MapSystem{id: 10}, %Mapping.MapSystem{id: 11}},
      {%Mapping.MapConnection{id: 2}, %Mapping.MapSystem{id: 11}, %Mapping.MapSystem{id: 12}},
      {%Mapping.MapConnection{id: 3}, %Mapping.MapSystem{id: 10}, %Mapping.MapSystem{id: 12}}
    ]

    assert Enum.map(Mapping.drawn_connections(connections), fn {conn, _, _} -> conn.id end) ==
             [1, 2]
  end

  test "collapse_hidden_ids/4 hides the branch beyond a collapsed system" do
    systems = Enum.map(1..5, &%Mapping.MapSystem{id: &1})
    connections = collapse_chain()

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new(), root_id: 1) ==
             MapSet.new()

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new([2]), root_id: 1) ==
             MapSet.new([3, 4, 5])

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new([1]), root_id: 1) ==
             MapSet.new([2, 3, 4, 5])

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new([4]), root_id: 1) ==
             MapSet.new([5])
  end

  test "collapse_hidden_ids/4 rolls up a branch even when a loop reconnects it" do
    systems = Enum.map(1..6, &%Mapping.MapSystem{id: &1})

    connections = [
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 2}},
      {nil, %Mapping.MapSystem{id: 2}, %Mapping.MapSystem{id: 3}},
      {nil, %Mapping.MapSystem{id: 3}, %Mapping.MapSystem{id: 4}},
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 5}},
      {nil, %Mapping.MapSystem{id: 5}, %Mapping.MapSystem{id: 6}},
      {nil, %Mapping.MapSystem{id: 4}, %Mapping.MapSystem{id: 6}}
    ]

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new([2]), root_id: 1) ==
             MapSet.new([3, 4])
  end

  test "collapse_hidden_ids/4 nests collapses and roots detached components" do
    systems = Enum.map(1..6, &%Mapping.MapSystem{id: &1})

    connections = [
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 2}},
      {nil, %Mapping.MapSystem{id: 2}, %Mapping.MapSystem{id: 3}},
      {nil, %Mapping.MapSystem{id: 3}, %Mapping.MapSystem{id: 4}}
    ]

    assert Mapping.collapse_hidden_ids(systems, connections, MapSet.new([2, 3]), root_id: 1) ==
             MapSet.new([3, 4])

    detached = [%Mapping.MapSystem{id: 5}, %Mapping.MapSystem{id: 6}]

    detached_connections = [
      {nil, %Mapping.MapSystem{id: 5}, %Mapping.MapSystem{id: 6}}
    ]

    assert Mapping.collapse_hidden_ids(detached, detached_connections, MapSet.new([5]),
             root_id: 1
           ) ==
             MapSet.new([6])
  end

  test "collapse_hidden_counts/4 counts what expanding a node alone would reveal" do
    systems = Enum.map(1..5, &%Mapping.MapSystem{id: &1})
    connections = collapse_chain()

    assert Mapping.collapse_hidden_counts(systems, connections, MapSet.new([2]), root_id: 1) ==
             %{2 => 3}

    counts = Mapping.collapse_hidden_counts(systems, connections, MapSet.new([2, 4]), root_id: 1)
    assert counts[2] == 2
    assert counts[4] == 0
  end

  test "chain_home_id/2 resolves the stored home solar system" do
    systems = [
      %Mapping.MapSystem{id: 7, solar_system_id: 30_000_142},
      %Mapping.MapSystem{id: 8, solar_system_id: 30_000_143}
    ]

    assert Mapping.chain_home_id(systems, %Mapping.Map{home_solar_system_id: 30_000_142}) == 7
    assert Mapping.chain_home_id(systems, %Mapping.Map{home_solar_system_id: 31_000_001}) == nil
    assert Mapping.chain_home_id(systems, %Mapping.Map{home_solar_system_id: nil}) == nil
  end

  defp collapse_chain do
    [
      {nil, %Mapping.MapSystem{id: 1}, %Mapping.MapSystem{id: 2}},
      {nil, %Mapping.MapSystem{id: 2}, %Mapping.MapSystem{id: 3}},
      {nil, %Mapping.MapSystem{id: 2}, %Mapping.MapSystem{id: 4}},
      {nil, %Mapping.MapSystem{id: 4}, %Mapping.MapSystem{id: 5}}
    ]
  end

  test "upsert_connection/4 unhides systems that regain a connection", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_104, name: "Reveal"})
    {:ok, map} = Mapping.create_map(%{name: "Reveal", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_511, name: "J500011"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_512, name: "J500012"})
    {:ok, c} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_513, name: "J500013"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "N770"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "AAA-002",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _deleted} = Mapping.delete_signature(sig, character)
    {1, 0, 2} = Mapping.sync_map_after_signature_change(a, [sig])

    {:ok, _, true} = Mapping.upsert_connection(map.mask_id, a.id, c.id, %{})

    names = Mapping.list_visible_systems(map.mask_id) |> Enum.map(& &1.name) |> Enum.sort()
    assert names == ["J500011", "J500013"]
  end

  test "auto_link_wormholes/2 links by signature id, unique code, and skips ambiguous codes", %{
    mask: mask
  } do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_102, name: "Auto Link"})
    {:ok, map} = Mapping.create_map(%{name: "Link", mask_id: mask.id})

    {:ok, p} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_601, name: "J600001"})
    {:ok, q} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_602, name: "J600002"})
    {:ok, r} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_603, name: "J600003"})
    {:ok, _s} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_604, name: "J600004"})

    {:ok, _} =
      Mapping.create_signature(
        p,
        %{
          sig_id: "UNI-001",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Z123)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        q,
        %{
          sig_id: "OTH-009",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Z123)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        p,
        %{
          sig_id: "AMB-001",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Y987)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        q,
        %{
          sig_id: "AMB-002",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Y987)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        r,
        %{
          sig_id: "AMB-003",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Y987)"
        },
        character
      )

    assert {0, 1, 0} = Mapping.sync_map_after_signature_change(p, [])

    assert %Mapping.MapConnection{hole_type: "Z123"} =
             Mapping.connection_between(map.mask_id, p.id, q.id)

    assert Mapping.connection_between(map.mask_id, p.id, r.id) == nil
  end

  test "prune_expired_signatures/1 drops connections backed by expired wormholes", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_103, name: "Expiry"})
    {:ok, map} = Mapping.create_map(%{name: "Expiry", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_701, name: "J700001"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 31_000_702, name: "J700002"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "E175"})

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "EXP-001",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (E175)"
        },
        character
      )

    past = DateTime.add(DateTime.utc_now(), -3600, :second)
    {:ok, _} = Mapping.update_signature(sig, %{expires_at: past}, character)

    assert {:ok, 1} = Mapping.prune_expired_signatures()

    assert Mapping.connection_between(map.mask_id, a.id, b.id) == nil
    assert Mapping.list_visible_systems(map.mask_id) == []
    assert length(Mapping.list_systems(map.mask_id)) == 2
  end

  test "prune_expired_signatures/1 keeps gates", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_104, name: "Gate Expiry"})
    {:ok, map} = Mapping.create_map(%{name: "Gate Expiry", mask_id: mask.id})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    past = NaiveDateTime.add(NaiveDateTime.utc_now(), -3600, :second)

    {:ok, sig} =
      Mapping.create_signature(
        a,
        %{
          sig_id: "GAT-001",
          kind: "signature",
          site_type: "gate",
          type_name: "Perimeter",
          expires_at: past
        },
        character
      )

    assert sig.expires_at == nil
    assert {:ok, 0} = Mapping.prune_expired_signatures()
    assert [%{sig_id: "GAT-001"}] = Mapping.list_signatures(a.id)
  end

  test "ensure_wormhole_signature/3 mirrors the code and is idempotent", %{mask: mask} do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 99_120, name: "Side Keeper"})
    {:ok, map} = Mapping.create_map(%{name: "Sides", mask_id: mask.id})

    {:ok, target} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J231710"})

    inserted_at = ~N[2026-12-03 18:26:30]
    request = %{code: "H900", sig_id: "SIA-756", life_length: 86_400, inserted_at: inserted_at}

    assert {:ok, signature} = Mapping.ensure_wormhole_signature(target, request, character)
    assert signature.sig_id == "SIA-756"
    assert signature.site_type == "wormhole"
    assert signature.type_name == "H900"
    assert signature.life_length == 86_400
    assert signature.inserted_at == ~U[2026-12-03 18:26:30Z]
    assert signature.expires_at == ~U[2026-12-04 18:26:30Z]
    assert signature.created_by_id == character.id

    assert {:ok, same} = Mapping.ensure_wormhole_signature(target, request, character)
    assert same.id == signature.id
    assert [_] = Mapping.list_signatures(target.id)

    assert {:ok, untyped} =
             Mapping.ensure_wormhole_signature(target, %{code: nil}, character)

    assert untyped.sig_id == "WHL-001"
    assert untyped.type_name == nil
  end
end
