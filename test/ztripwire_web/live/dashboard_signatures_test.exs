defmodule ZtripwireWeb.Dashboard.SignaturesTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "add button opens a modal and creates a signature", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    refute render(view) =~ "sig-modal"

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    assert render(view) =~ "sig-modal"
    assert render(view) =~ "Add Signature"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "QWE-123", "kind" => "signature", "site_type" => "wormhole"}
    })

    html = render(view)
    assert html =~ "QWE-123"
    refute html =~ "sig-modal"

    assert [%Mapping.Signature{sig_id: "QWE-123"}] = Mapping.list_signatures(system.id)
  end

  test "adding an untyped wormhole signature creates a placeholder node on the map", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "XXX-000", "kind" => "signature", "site_type" => "wormhole"}
    })

    placeholder = Enum.find(Mapping.list_systems(map.mask_id), & &1.unknown)
    assert %Mapping.MapSystem{} = placeholder
    assert has_element?(view, "#node-#{placeholder.id}")

    {x, y} = view_pos(map, placeholder.id)
    refute {x, y} == {0.0, 0.0}

    assert [connection] =
             Enum.filter(Mapping.list_connections(map.mask_id), &(&1.hole_type in [nil, ""]))

    assert connection.from_system_id in [system.id, placeholder.id]
    assert connection.to_system_id in [system.id, placeholder.id]

    view |> element("#node-#{placeholder.id}") |> render_click()

    html = render(view)
    assert html =~ "Edit Signature"
    assert html =~ ~s|name="sig[prefix]" value="XXX"|
    assert html =~ ~s|name="sig[number]" value="000"|
    assert html =~ "J150321 Side"
    assert view |> element("#topbar-system") |> render() =~ "J150321"
    refute view |> element("#node-#{placeholder.id}") |> render() =~ "fill-primary/30"
  end

  test "adding a signature on a known-space character node promotes the real system", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")
    seed_catalog([%{solar_system_id: 30_000_142, name: "Jita", security: 0.9}])

    {:ok, other} = Accounts.upsert_character(%{eve_id: 42_500, name: "Alt Pilot"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    Ztripwire.Tracking.Presence.put(other.eve_id, %{
      solar_system_id: 30_000_142,
      system_name: "Jita",
      character_on_chain: true
    })

    Ztripwire.Tracking.Presence.add_viewer(other.eve_id, self(), %{
      mask_id: mask.id,
      map_id: map.id
    })

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, view, _html} = live(session, ~p"/Jita")
    assert has_element?(view, "#node--30000142[data-ephemeral='true']")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "JIT-001", "kind" => "signature", "site_type" => "unknown"}
    })

    jita = Mapping.get_system_by_solar(mask.id, 30_000_142)
    assert jita
    assert [%Mapping.Signature{sig_id: "JIT-001"}] = Mapping.list_signatures(jita.id)
    refute render(view) =~ "sig-modal"
  end

  test "saving a gate signature generates a permanent gate without an ID entry", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-change='sig-form-change']")
    |> render_change(%{"sig" => %{"site_type" => "gate"}})

    refute has_element?(view, "#sig-modal input[name='sig[prefix]']")
    refute has_element?(view, "#sig-modal input[name='sig[days]']")
    assert render(view) =~ "Permanent — gates do not expire"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{"sig" => %{"kind" => "signature", "site_type" => "gate"}})

    assert [gate] = Mapping.list_signatures(system.id)
    assert gate.site_type == "gate"
    assert gate.sig_id =~ ~r/^GATE-\d+$/
    assert gate.life_length == nil
    assert gate.expires_at == nil

    html = render(view)
    assert html =~ "Gate"
    assert html =~ "Permanent"
    refute html =~ gate.sig_id
  end

  test "gate signatures list and link valid stargate neighbours", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/Jita")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-change='sig-form-change']")
    |> render_change(%{"sig" => %{"site_type" => "gate"}})

    assert has_element?(
             view,
             "#sig-modal select[name='sig[type_name]'] option[value='Perimeter']"
           )

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "sig_id" => "GAT-002",
        "kind" => "signature",
        "site_type" => "gate",
        "type_name" => "Perimeter"
      }
    })

    perimeter = Mapping.get_system_by_solar(mask.id, 30_000_144)
    assert perimeter

    connection = Mapping.connection_between(mask.id, jita.id, perimeter.id)
    assert connection
    assert Mapping.gate_connection?(connection)

    assert [%Mapping.Signature{site_type: "gate", type_name: "Perimeter"}] =
             Mapping.list_signatures(jita.id)
  end

  test "signature editor saves the hidden type id and bookmark and keeps the scan time", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    assert render(view) =~ "Edit Signature"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "sig_id" => "ABC-123",
        "kind" => "signature",
        "site_type" => "wormhole",
        "type_name" => "Unstable Wormhole (K162)",
        "type_id" => "30744",
        "life_length" => "259200",
        "bookmark" => "Two"
      }
    })

    refute render(view) =~ "sig-modal"

    reloaded = Mapping.get_signature!(sig.id)
    assert reloaded.type_id == 30_744
    assert reloaded.bookmark == "Two"
    assert NaiveDateTime.compare(reloaded.inserted_at, sig.inserted_at) == :eq
    assert NaiveDateTime.diff(reloaded.expires_at, reloaded.inserted_at) == 259_200
  end

  test "signature editor links both sides through the leads select", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, far} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _connection, true} =
      Mapping.upsert_connection(map.mask_id, system.id, far.id, %{hole_type: "K162"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    before_submit = DateTime.utc_now()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "prefix" => "ABC",
        "number" => "123",
        "kind" => "signature",
        "site_type" => "wormhole",
        "wormhole_code" => "K162",
        "type_name" => "Unstable Wormhole",
        "days" => "1",
        "hours" => "0",
        "minutes" => "0",
        "life_status" => "critical",
        "mass_status" => "critical",
        "leads_to" => "J150322",
        "other_prefix" => "DEF",
        "other_number" => "456",
        "other_wormhole_code" => "K162",
        "other_type_name" => "Unstable Wormhole"
      }
    })

    updated = Mapping.get_signature!(sig.id)
    assert updated.life_length == 86_400
    assert DateTime.compare(updated.inserted_at, sig.inserted_at) == :eq

    assert DateTime.diff(updated.expires_at, before_submit, :second) in 14_399..14_410

    assert updated.type_name == "Unstable Wormhole (K162)"

    connection = Mapping.connection_between(map.mask_id, system.id, far.id)
    assert connection.mass_status == "critical"
    assert connection.time_status == "critical"

    row = view |> element("#signature-#{sig.id}") |> render()
    assert row =~ "EOL"

    path = view |> element("#connection-#{connection.id}") |> render()
    assert path =~ ~s(stroke-dasharray="4")

    assert [%Mapping.Signature{sig_id: "DEF-456"}] = Mapping.list_signatures(far.id)
  end

  test "editing leads adds the far-side signature when no other side is typed", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, far} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _connection, true} =
      Mapping.upsert_connection(map.mask_id, system.id, far.id, %{hole_type: "H900"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (H900)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    params = %{
      "sig" => %{
        "prefix" => "ABC",
        "number" => "123",
        "kind" => "signature",
        "site_type" => "wormhole",
        "wormhole_code" => "H900",
        "type_name" => "Unstable Wormhole",
        "days" => "1",
        "hours" => "0",
        "minutes" => "0",
        "life_status" => "stable",
        "mass_status" => "stable",
        "leads_to" => "J150322"
      }
    }

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(params)

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(params)

    assert [%Mapping.Signature{sig_id: "ABC-123", type_name: "H900"}] = wormholes(far.id)
  end

  test "global paste imports signatures for a selected system", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "ABC-123\tCosmic Signature\tUnstable Wormhole (Z647)"
    })

    html = render(view)
    assert html =~ "ABC-123"
    assert html =~ "Unstable Wormhole (Z647)"

    assert [%Mapping.Signature{} = sig] = Mapping.list_signatures(system.id)
    assert sig.sig_id == "ABC-123"
    assert sig.type_name == "Unstable Wormhole (Z647)"
  end

  test "global paste imports anomaly scans with scan percentage and distance", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" =>
        "AWM-472\tCosmic Anomaly\tCombat Site\tGuristas Refuge\t100.0%\t2.66 AU\n" <>
          "DDG-303\tCosmic Anomaly\tCombat Site\tGuristas Refuge\t100.0%\t10.38 AU"
    })

    html = render(view)
    assert html =~ "AWM-472"
    assert html =~ "DDG-303"
    assert html =~ "Guristas Refuge"
    assert html =~ ~s(>Combat</span>)
    refute html =~ ~s(>Anomaly</span>)

    assert [awm, ddg] = Enum.sort_by(Mapping.list_signatures(system.id), & &1.sig_id)

    assert awm.sig_id == "AWM-472"
    assert awm.kind == "anomaly"
    assert awm.site_type == "combat"
    assert awm.type_name == "Guristas Refuge"

    assert ddg.sig_id == "DDG-303"
    assert ddg.kind == "anomaly"
    assert ddg.site_type == "combat"
    assert ddg.type_name == "Guristas Refuge"
  end

  test "global paste labels ore anomalies by site type", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "JUQ-249\tCosmic Anomaly\tOre Site\tMedium Arkonor and Bistot Deposit"
    })

    html = render(view)
    assert html =~ "Medium Arkonor and Bistot Deposit"
    assert html =~ ~s(>Ore</span>)
    refute html =~ ~s(>Anomaly</span>)
  end

  test "global paste imports Tripwire table rows", %{
    conn: conn,
    character: character
  } do
    {mask, map, system} = setup_with_system(%{character: character}, "J231710")

    seed_catalog([
      %{solar_system_id: 2, name: "J212302", security: -1.0},
      %{solar_system_id: 3, name: "J121921", security: -1.0},
      %{solar_system_id: 4, name: "Tabbetzur", security: 0.0}
    ])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J231710")

    view
    |> render_click("global-paste", %{
      "text" =>
        "BMY-489,data,Unsecured Frontier Digital Nexus,Betus Prime,2026-12-03 07:07:26,172800,2026-12-05 07:07:26,D McRelic,2026-12-03 14:27:07\n" <>
          "IRI-870,ore,Average Frontier Deposit,D McRelic,2026-12-03 14:42:03,172800,2026-12-05 14:42:03,D McRelic,2026-12-03 14:42:03\n" <>
          "DIC-775,wormhole,H900,J231710,J212302,stable,stable,Scheweps,2026-12-03 18:26:30,86400,2026-12-04 18:26:30,Aurelia Naari,2026-12-03 19:39:07\n" <>
          "GLX-056,wormhole,C247,J231710,J121921,critical,stable,Aurelia Naari,2026-12-03 18:27:40,57600,2026-12-04 10:27:40,Tripwire,2026-12-04 06:27:46\n" <>
          "IYS-904,wormhole,null,J231710,Tabbetzur,stable,stable,jenny Laduko,2026-12-03 23:30:48,259200,2026-12-06 23:30:48,Alain Maulerant,2026-12-04 02:29:14\n" <>
          "NXF-286,combat,Frontier Barracks,Alain Maulerant,2026-12-04 02:21:36,86400,2026-12-05 02:21:36,Alain Maulerant,2026-12-04 02:21:36"
    })

    html = render(view)
    assert html =~ "Unsecured Frontier Digital Nexus"
    assert html =~ "Average Frontier Deposit"
    assert html =~ "Frontier Barracks"
    assert html =~ "Tabbetzur"
    assert html =~ ~s(>Data</span>)
    assert html =~ ~s(>Ore</span>)
    assert html =~ ~s(>Combat</span>)

    signatures = Map.new(Mapping.list_signatures(system.id), &{&1.sig_id, &1})

    assert signatures["BMY-489"].site_type == "data"
    assert signatures["BMY-489"].type_name == "Unsecured Frontier Digital Nexus"
    assert signatures["BMY-489"].life_length == 172_800
    assert signatures["BMY-489"].inserted_at == ~U[2026-12-03 07:07:26Z]
    assert signatures["IRI-870"].site_type == "ore"
    assert signatures["DIC-775"].site_type == "wormhole"
    assert signatures["DIC-775"].type_name == "H900"
    assert signatures["DIC-775"].life_length == 86_400
    assert signatures["IYS-904"].type_name == nil

    dic = Mapping.get_system_by_solar(mask.id, 2)
    glx = Mapping.get_system_by_solar(mask.id, 3)
    iys = Mapping.get_system_by_solar(mask.id, 4)
    assert dic && glx && iys

    positions = Mapping.view_positions(map)
    assert positions[dic.id]
    assert positions[glx.id]
    assert positions[iys.id]
    refute positions[dic.id] == positions[glx.id]

    dic_connection = Mapping.connection_between(mask.id, system.id, dic.id)
    assert dic_connection.hole_type == "H900"
    assert dic_connection.time_status == "stable"
    assert dic_connection.mass_status == "stable"

    glx_connection = Mapping.connection_between(mask.id, system.id, glx.id)
    assert glx_connection.hole_type == "C247"
    assert glx_connection.time_status == "critical"
    assert glx_connection.mass_status == "stable"

    assert Mapping.connection_between(mask.id, system.id, iys.id)

    assert [%Mapping.Signature{sig_id: "DIC-775", type_name: "H900"}] = wormholes(dic.id)
    assert [%Mapping.Signature{sig_id: "GLX-056", type_name: "C247"}] = wormholes(glx.id)
    assert [%Mapping.Signature{sig_id: "IYS-904", type_name: nil}] = wormholes(iys.id)
  end

  test "re-pasting the same Tripwire wormhole rows keeps one counterpart per target", %{
    conn: conn,
    character: character
  } do
    {mask, _map, system} = setup_with_system(%{character: character}, "J231710")

    seed_catalog([%{solar_system_id: 2, name: "J212302", security: -1.0}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J231710")

    row =
      "DIC-775,wormhole,H900,J231710,J212302,stable,stable,Scheweps," <>
        "2026-12-03 18:26:30,86400,2026-12-04 18:26:30,Aurelia Naari,2026-12-03 19:39:07"

    render_click(view, "global-paste", %{"text" => row})
    render_click(view, "global-paste", %{"text" => row})

    target = Mapping.get_system_by_solar(mask.id, 2)
    assert target
    assert [%Mapping.Signature{site_type: "wormhole", type_name: "H900"}] = wormholes(target.id)

    assert length(Mapping.list_connections(mask.id) |> Enum.filter(&(&1.source == "tripwire"))) ==
             1

    assert Mapping.connection_between(mask.id, system.id, target.id)
  end

  test "global paste rejects text over the size limit", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")
    oversized = String.duplicate("ABC-123\tCosmic Signature\tUnstable Wormhole (Z647)\n", 5_000)

    html = render_click(view, "global-paste", %{"text" => oversized})

    assert html =~ "Scan paste is too large"
    assert Mapping.list_signatures(system.id) == []
  end

  test "signatures pasted on one tab show on every tab of the mask", %{
    conn: conn,
    character: character
  } do
    {mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, _map} =
      Mapping.update_map(map, %{
        home_solar_system_id: system.solar_system_id,
        home_name: system.name
      })

    {:ok, _second} =
      Mapping.create_map(%{
        name: "Chain 2",
        mask_id: mask.id,
        home_solar_system_id: system.solar_system_id,
        home_name: system.name
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "ABC-123\tCosmic Signature\tUnstable Wormhole (Z647)"
    })

    view |> element("#chainTabs button[title='Chain 2']") |> render_click()

    render_patch(view, "/J150321")

    assert render(view) =~ "ABC-123"
    assert render(view) =~ "Unstable Wormhole (Z647)"
    assert [%Mapping.Signature{}] = Mapping.list_signatures(system.id)
  end

  test "global paste offers to delete signatures missing from the paste", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "OLD-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    assert render(view) =~ "OLD-001"

    paste_without_old(view)

    html = render(view)
    assert html =~ "NEW-002"
    assert html =~ "stale-toast"
    assert html =~ "OLD-001"

    view |> element("#stale-toast button[phx-click='dismiss-stale']") |> render_click()

    html = render(view)
    refute html =~ "stale-toast"
    assert html =~ "OLD-001"
    assert length(Mapping.list_signatures(system.id)) == 2

    paste_without_old(view)

    assert render(view) =~ "stale-toast"

    view |> element("#stale-toast button[phx-click='delete-stale']") |> render_click()

    html = render(view)
    assert html =~ "NEW-002"
    refute html =~ "OLD-001"
    refute html =~ "stale-toast"
    assert [%Mapping.Signature{sig_id: "NEW-002"}] = Mapping.list_signatures(system.id)
  end

  test "confirming the stale toast drops wormhole connections and hides orphan nodes", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, neighbour} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, lone} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, neighbour.id, %{hole_type: "O477"})

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (O477)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    assert render(view) =~ "stale-toast"

    view |> element("#stale-toast button[phx-click='delete-stale']") |> render_click()

    html = render(view)
    refute html =~ "stale-toast"
    refute html =~ "ABC-123"

    assert Mapping.connection_between(map.mask_id, system.id, neighbour.id) == nil

    assert %Mapping.MapSystem{hidden_at: hidden} = Mapping.get_system!(neighbour.id)
    refute is_nil(hidden)
    assert is_nil(Mapping.get_system!(lone.id).hidden_at)

    assert html =~ "J150323"
    refute html =~ "J150322"
  end

  test "removing missing signatures hides chains detached from home", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: 1, home_name: "J150321"})
    {:ok, branch} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, leaf} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, home_link, _} =
      Mapping.upsert_connection(map.mask_id, home.id, branch.id, %{hole_type: "N770"})

    {:ok, branch_link, _} =
      Mapping.upsert_connection(map.mask_id, branch.id, leaf.id, %{hole_type: "B274"})

    {:ok, _} =
      Mapping.create_signature(
        home,
        %{
          sig_id: "AAA-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        branch,
        %{
          sig_id: "BBB-456",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    assert render(view) =~ "stale-toast"

    view |> element("#stale-toast button[phx-click='delete-stale']") |> render_click()

    assert Mapping.connection_between(map.mask_id, home.id, branch.id) == nil
    assert Mapping.connection_between(map.mask_id, branch.id, leaf.id) != nil
    refute is_nil(Mapping.get_system!(branch.id).hidden_at)
    assert is_nil(Mapping.get_system!(home.id).hidden_at)
    assert Mapping.list_signatures(home.id) |> Enum.map(& &1.sig_id) == ["NEW-002"]
    assert Mapping.list_signatures(branch.id) == []

    html = render(view)
    assert html =~ "J150321"
    refute html =~ "J150322"
    refute html =~ "J150323"

    refute has_element?(view, "#connection-#{home_link.id}")
    refute has_element?(view, "#connection-#{branch_link.id}")
  end

  test "pasting wormhole signatures auto-links systems sharing the scan", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "J150099"})

    {:ok, _} =
      Mapping.create_signature(
        jita,
        %{
          sig_id: "TUV-679",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (M555)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "TUV-679\tCosmic Signature\tUnstable Wormhole (M555)\t100.00%\t1.21 AU"
    })

    assert %Mapping.MapConnection{hole_type: "M555"} =
             connection =
             Mapping.connection_between(map.mask_id, system.id, jita.id)

    assert render(view) =~ "connection-#{connection.id}"
  end

  test "global paste with no valid signatures changes nothing", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view |> render_click("global-paste", %{"text" => "nothing to see here"})

    html = render(view)
    refute html =~ "stale-toast"
    assert Mapping.list_signatures(system.id) == []
  end

  test "signature editor shows the upstream type select and wormhole fields", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, _sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_change(%{"sig" => %{"site_type" => "wormhole"}})

    html = view |> element("#sig-modal") |> render()

    assert html =~ ~s|<select name="sig[site_type]"|
    refute html =~ ~s|<select name="sig[kind]"|

    labels = ~w(Unknown Combat Wormhole Ore Data Gas Relic)
    positions = Enum.map(labels, fn label -> elem(:binary.match(html, label), 0) end)
    assert positions == Enum.sort(positions)

    assert html =~ ~s|name="sig[wormhole_code]"|
    assert html =~ ~s|name="sig[leads_to]"|
    assert html =~ ~s|name="sig[life_status]"|
    assert html =~ ~s|name="sig[mass_status]"|
    assert html =~ "EOL"
    assert html =~ "1h"
    assert html =~ "50%"
    assert html =~ "10%"
  end

  test "choosing a wormhole type fills the length and mirrors K162", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    html =
      view
      |> element("#sig-modal form[phx-submit='save-signature']")
      |> render_change(%{"sig" => %{"site_type" => "wormhole", "wormhole_code" => "Z647"}})

    assert html =~ ~s|name="sig[other_wormhole_code]" value="K162"|
    assert html =~ ~s|name="sig[days]" value="0"|
    assert html =~ ~s|name="sig[hours]" value="16"|
    assert html =~ ~s|name="sig[minutes]" value="0"|
  end

  test "a class in leads relabels the far placeholder", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, unknown} = Mapping.add_unknown_system(map)

    {:ok, _connection, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, unknown.id, %{hole_type: "K162"})

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "prefix" => "ABC",
        "number" => "123",
        "site_type" => "wormhole",
        "wormhole_code" => "K162",
        "type_name" => "Unstable Wormhole",
        "days" => "3",
        "hours" => "0",
        "minutes" => "0",
        "life_status" => "stable",
        "mass_status" => "stable",
        "leads_to" => "Class-5"
      }
    })

    reloaded = Mapping.get_system!(unknown.id)
    refute reloaded.unknown
    assert reloaded.name == "Class-5"
    assert reloaded.sys_class == "C5"
    assert Mapping.connection_between(map.mask_id, system.id, unknown.id)
  end

  test "selected signatures can be copied and bulk deleted", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, first} =
      Mapping.create_signature(system, %{sig_id: "AAA-111", type_name: "Forsaken Hub"}, character)

    {:ok, second} =
      Mapping.create_signature(
        system,
        %{sig_id: "BBB-222", type_name: "Ruined Data Site"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view |> element("#signature-#{first.id}") |> render_click(%{"id" => first.id})

    view
    |> element("#signature-#{second.id}")
    |> render_click(%{"id" => second.id, "ctrlKey" => true})

    view |> element("#copy-selected-signatures") |> render_click()
    assert_push_event(view, "clipboard-write", %{text: text})
    assert text =~ "AAA-111"
    assert text =~ "BBB-222"

    refute has_element?(view, "#delete-selected-signatures")

    view |> element("#signatures-table") |> render_hook("delete-selected", %{})

    assert render(view) =~ "Deleted 2 signatures"
    assert Mapping.list_signatures(system.id) == []
  end

  test "bulk deleting every signature handles multiple same-code connections", %{
    conn: conn,
    character: character
  } do
    {mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other_a} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, other_b} =
      Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, _, _} = Mapping.upsert_connection(mask.id, system.id, other_a.id, %{hole_type: "F216"})
    {:ok, _, _} = Mapping.upsert_connection(mask.id, system.id, other_b.id, %{hole_type: "F216"})

    {:ok, _first} =
      Mapping.create_signature(
        system,
        %{sig_id: "AAA-311", site_type: "wormhole", type_name: "Unstable Wormhole (F216)"},
        character
      )

    {:ok, _second} =
      Mapping.create_signature(
        system,
        %{sig_id: "BBB-312", site_type: "wormhole", type_name: nil},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view |> element("#signatures-table") |> render_hook("select-all", %{})
    view |> element("#signatures-table") |> render_hook("delete-selected", %{})

    assert render(view) =~ "Deleted 2 signatures"
    assert Mapping.list_signatures(system.id) == []
  end

  test "row delete removes the selection when the row is selected, otherwise only that row", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, first} =
      Mapping.create_signature(system, %{sig_id: "AAA-111", type_name: "Forsaken Hub"}, character)

    {:ok, second} =
      Mapping.create_signature(
        system,
        %{sig_id: "BBB-222", type_name: "Ruined Data Site"},
        character
      )

    {:ok, third} =
      Mapping.create_signature(system, %{sig_id: "CCC-333", type_name: "Gas Site"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view |> element("#signature-#{first.id}") |> render_click(%{"id" => first.id})

    view
    |> element("#signature-#{second.id}")
    |> render_click(%{"id" => second.id, "ctrlKey" => true})

    assert view
           |> element("#signature-#{second.id} button[phx-click='delete-signature']")
           |> render() =~ ~s(data-confirm="Delete selected signatures?")

    view
    |> element("#signature-#{second.id} button[phx-click='delete-signature']")
    |> render_click()

    assert render(view) =~ "Deleted 2 signatures"
    assert Enum.map(Mapping.list_signatures(system.id), & &1.id) == [third.id]

    view
    |> element("#signature-#{third.id} button[phx-click='delete-signature']")
    |> render_click()

    assert render(view) =~ "Deleted 1 signature"
    assert Mapping.list_signatures(system.id) == []
  end

  test "signature table shows the mass status of a linked wormhole", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, target} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, target.id, %{
        hole_type: "N770",
        mass_status: "destab"
      })

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    table = view |> element("#signatures table") |> render()
    assert table =~ "Mass"
    assert table =~ "Destab"
  end

  test "linked wormhole names use the destination class color and effect icon", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, target} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_004,
        name: "J150324",
        sys_class: "C4",
        effect: "Pulsar"
      })

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, target.id, %{hole_type: "N770"})

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    table = view |> element("#signatures table") |> render()

    assert table =~ "background-color: #A855F7"
    assert table =~ ~s(data-effect="Pulsar")
  end

  test "an unlabelled wormhole paired with a known system shows its destination", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, joamma} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_004_086,
        name: "Joamma",
        security: 0.5
      })

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, system.id, joamma.id)

    for row <- [system, joamma] do
      {:ok, _} =
        Mapping.create_signature(
          row,
          %{sig_id: "OXX-600", site_type: "wormhole"},
          character
        )
    end

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    table = view |> element("#signatures table") |> render()

    assert table =~ "Joamma (HS)"
    refute table =~ "unknown"
  end

  test "linked wormhole names fall back to security colors and grey when unlinked", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, target} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, target.id, %{hole_type: "B274"})

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (B274)"
        },
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-124",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (Q003)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    table = view |> element("#signatures table") |> render()

    assert table =~ "background-color: #50D25A"
    assert table =~ "background-color: #6b7280"
  end

  test "signature table shows the age and life state of a signature", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, scanned} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-123",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N770)"
        },
        character
      )

    {:ok, _eol} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-124",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N771)",
          life_length: 2 * 3600
        },
        character
      )

    {:ok, _critical} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "ABC-125",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (N772)",
          life_length: 600
        },
        character
      )

    Repo.update!(
      Ecto.Changeset.change(scanned,
        inserted_at:
          DateTime.utc_now() |> DateTime.add(-7500, :second) |> DateTime.truncate(:second)
      )
    )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    table = view |> element("#signatures table") |> render()

    assert table =~ "Age"
    assert table =~ "Life"
    assert table =~ "Stable"
    assert table =~ "EOL"
    assert table =~ "Critical"
    assert table =~ ~r/2h 0[0-5]m/
  end

  test "clicking a signature column header sorts and toggles direction", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J000000")

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{sig_id: "AAA-001", type_name: "Zeta Site"},
        character
      )

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{sig_id: "BBB-002", type_name: "Alpha Site"},
        character
      )

    {:ok, other} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 2,
        name: "J000001"
      })

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, system.id, other.id, %{})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J000000")

    view
    |> element("#signatures th button[phx-value-column='name']")
    |> render_click()

    table = view |> element("#signatures table") |> render()
    assert at(table, "BBB-002") < at(table, "AAA-001")

    assert view |> element("#signatures th[data-column='name']") |> render() =~
             ~s(aria-sort="ascending")

    view
    |> element("#signatures th button[phx-value-column='name']")
    |> render_click()

    table = view |> element("#signatures table") |> render()
    assert at(table, "AAA-001") < at(table, "BBB-002")

    assert view |> element("#signatures th[data-column='name']") |> render() =~
             ~s(aria-sort="descending")

    render_patch(view, "/J000001")

    assert view |> element("#signatures th[data-column='name']") |> render() =~
             ~s(aria-sort="descending")

    assert Settings.get(character).signature_sort_column == "name"
    assert Settings.get(character).signature_sort_dir == "desc"
  end

  test "signature column order is remembered per character", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    order = ~w(name type status mass life age id)

    view
    |> element("#signatures-table")
    |> render_hook("reorder-columns", %{"order" => order})

    assert Settings.get(character).signature_columns == order

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    header = view |> element("#signature-columns") |> render()

    positions =
      for column <- order do
        :binary.match(header, ~s(data-column="#{column}")) |> elem(0)
      end

    assert positions == Enum.sort(positions)
  end

  test "clicking signature rows selects them, ctrl toggles and ctrl-a selects all", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J000000")

    {:ok, first} = Mapping.create_signature(system, %{sig_id: "AAA-001"}, character)
    {:ok, second} = Mapping.create_signature(system, %{sig_id: "BBB-002"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J000000")

    view |> element("#signature-#{first.id}") |> render_click()

    assert view |> element("#signature-#{first.id}") |> render() =~ ~s(data-selected="true")
    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="false")

    view |> element("#signature-#{second.id}") |> render_click(%{"ctrlKey" => true})

    assert view |> element("#signature-#{first.id}") |> render() =~ ~s(data-selected="true")
    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="true")

    view |> element("#signature-#{first.id}") |> render_click(%{"ctrlKey" => true})

    assert view |> element("#signature-#{first.id}") |> render() =~ ~s(data-selected="false")
    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="true")

    view |> element("#signatures th button[phx-value-column='name']") |> render_click()

    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="true")

    view |> element("#signatures table") |> render_hook("select-all", %{})

    assert view |> element("#signature-#{first.id}") |> render() =~ ~s(data-selected="true")
    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="true")
  end

  test "switching systems clears the signature selection", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J000000")

    {:ok, first} = Mapping.create_signature(system, %{sig_id: "AAA-001"}, character)

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J000001"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, system.id, other.id, %{})
    {:ok, second} = Mapping.create_signature(other, %{sig_id: "BBB-002"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J000000")

    view |> element("#signature-#{first.id}") |> render_click()
    assert view |> element("#signature-#{first.id}") |> render() =~ ~s(data-selected="true")

    render_patch(view, "/J000001")

    assert view |> element("#signature-#{second.id}") |> render() =~ ~s(data-selected="false")
  end

  test "signature column headers and body cells can be reordered", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J000000")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "AAA-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J000000")

    assert column_keys(view |> element("#signature-columns") |> render()) ==
             ~w(status id type age name life mass)

    view
    |> element("#signature-columns")
    |> render_hook("reorder-columns", %{"order" => ~w(name id type mass age life status)})

    header_html = view |> element("#signature-columns") |> render()
    assert column_keys(header_html) == ~w(name id type mass age life status)

    table = view |> element("#signatures table") |> render()

    assert column_keys(table) ==
             ~w(name id type mass age life status name id type mass age life status)

    view
    |> element("#signature-columns")
    |> render_hook("reorder-columns", %{"order" => ~w(name bogus name)})

    assert column_keys(view |> element("#signature-columns") |> render()) ==
             ~w(name status id type age life mass)
  end

  test "narrow containers lead with status, name, type, life and age columns", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J000000")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "AAA-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J000000")

    assert column_keys(view |> element("#signature-columns") |> render()) ==
             ~w(status id type age name life mass)

    view
    |> element(".signatures-scroll")
    |> render_hook("mobile-columns", %{"mobile" => true})

    assert column_keys(view |> element("#signature-columns") |> render()) ==
             ~w(status name type life age id mass)

    assert column_keys(view |> element("#signatures table") |> render()) ==
             ~w(status name type life age id mass status name type life age id mass)

    view
    |> element(".signatures-scroll")
    |> render_hook("mobile-columns", %{"mobile" => false})

    assert column_keys(view |> element("#signature-columns") |> render()) ==
             ~w(status id type age name life mass)
  end

  test "delete then undo restores the signature", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J000000")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, sig} =
      Mapping.create_signature(system, %{sig_id: "XYZ-010"}, character)

    render_click(view, "select-system", %{"id" => to_string(system.id)})

    assert render(view) =~ "XYZ-010"

    view
    |> element("#signature-#{sig.id} button[phx-click='delete-signature']")
    |> render_click()

    refute render(view) =~ "XYZ-010"

    view |> element("button[phx-click='undo']") |> render_click()

    assert render(view) =~ "XYZ-010"
    assert [_restored] = Mapping.list_signatures(system.id)

    view |> element("button[phx-click='redo']") |> render_click()

    refute render(view) =~ "XYZ-010"
    assert Mapping.list_signatures(system.id) == []
  end

  test "add then undo removes the signature and redo restores it", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "UND-001", "kind" => "signature", "site_type" => "unknown"}
    })

    assert render(view) =~ "UND-001"

    view |> element("button[phx-click='undo']") |> render_click()

    refute render(view) =~ "UND-001"
    assert Mapping.list_signatures(system.id) == []

    view |> element("button[phx-click='redo']") |> render_click()

    assert render(view) =~ "UND-001"
    assert [%Mapping.Signature{sig_id: "UND-001"}] = Mapping.list_signatures(system.id)
  end

  test "edit then undo restores the old signature and redo reapplies the edit", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, sig} =
      Mapping.create_signature(
        system,
        %{sig_id: "EDT-001", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element("#signature-#{sig.id} button.btn-ghost[title='Edit signature']")
    |> render_click()

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{
        "sig_id" => "EDT-001",
        "kind" => "signature",
        "site_type" => "wormhole",
        "type_name" => "Unstable Wormhole",
        "wormhole_code" => "O477"
      }
    })

    assert [%Mapping.Signature{type_name: "Unstable Wormhole (O477)"}] =
             Mapping.list_signatures(system.id)

    view |> element("button[phx-click='undo']") |> render_click()

    assert [%Mapping.Signature{type_name: "Unstable Wormhole (K162)"}] =
             Mapping.list_signatures(system.id)

    view |> element("button[phx-click='redo']") |> render_click()

    assert [%Mapping.Signature{type_name: "Unstable Wormhole (O477)"}] =
             Mapping.list_signatures(system.id)
  end

  test "undo restores signatures removed by the stale paste prompt", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "OLD-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    view |> element("#stale-toast button[phx-click='delete-stale']") |> render_click()

    assert [%Mapping.Signature{sig_id: "NEW-002"}] = Mapping.list_signatures(system.id)

    view |> element("button[phx-click='undo']") |> render_click()

    assert Enum.sort(Enum.map(Mapping.list_signatures(system.id), & &1.sig_id)) ==
             ["NEW-002", "OLD-001"]

    view |> element("button[phx-click='redo']") |> render_click()

    assert [%Mapping.Signature{sig_id: "NEW-002"}] = Mapping.list_signatures(system.id)
  end

  test "deleting a signature outside the selection is ignored", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, foreign_mask} = Masks.create_mask(%{name: "Foreign", kind: "corporation"})
    {:ok, foreign_map} = Mapping.create_map(%{name: "Foreign", mask_id: foreign_mask.id})

    {:ok, foreign_system} =
      Mapping.add_system_to_map(foreign_map, %{solar_system_id: 31_000_778, name: "J188888"})

    {:ok, foreign_sig} =
      Mapping.create_signature(
        foreign_system,
        %{sig_id: "ZZZ-999", site_type: "unknown"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_click(view, "delete-signature", %{"id" => foreign_sig.id})

    assert Mapping.get_signature(foreign_sig.id) != nil
  end

  test "stale toast has no auto-dismiss hook", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "OLD-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    assert render(view) =~ "stale-toast"

    stale_html = view |> element("#stale-toast") |> render()
    assert stale_html =~ "mt-16"
    refute stale_html =~ "AutoDismiss"
  end

  test "adding a signature to an off-chain gate system promotes it to the chain", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Perimeter")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    assert render(view) =~ "sig-modal"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "PER-001", "kind" => "signature", "site_type" => "unknown"}
    })

    perimeter = Mapping.get_system_by_solar(mask.id, 30_000_144)
    assert perimeter
    assert perimeter.name == "Perimeter"

    connection = Mapping.connection_between(mask.id, jita.id, perimeter.id)
    assert connection
    assert Mapping.gate_connection?(connection)
    assert connection.hole_type == "GATE"
    assert connection.source == "gate"
    assert connection.jumps == 1

    assert [%Mapping.Signature{sig_id: "PER-001"}] = Mapping.list_signatures(perimeter.id)

    html = render(view)
    assert html =~ "Perimeter added to the chain"
    assert html =~ ~s|id="connection-#{connection.id}"|
    refute html =~ "1 jump from Jita"
  end

  test "the system widget adds an off-chain gate system to the chain", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Perimeter")

    assert has_element?(view, "#system-add-to-chain")
    view |> element("#system-add-to-chain") |> render_click()

    html = render(view)
    assert html =~ "Perimeter added to the chain"

    perimeter = Mapping.get_system_by_solar(mask.id, 30_000_144)
    assert perimeter
    assert Mapping.connection_between(mask.id, jita.id, perimeter.id)

    assert [%Mapping.Signature{site_type: "gate", type_name: "Perimeter"}] =
             Mapping.list_signatures(jita.id)

    refute has_element?(view, "#system-add-to-chain")
  end

  test "pasting scans on an off-chain gate system promotes it to the chain", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Perimeter")

    view
    |> render_click("global-paste", %{
      "text" => "PER-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    perimeter = Mapping.get_system_by_solar(mask.id, 30_000_144)
    assert perimeter
    assert Mapping.connection_between(mask.id, jita.id, perimeter.id)
    assert [%Mapping.Signature{sig_id: "PER-002"}] = Mapping.list_signatures(perimeter.id)
    assert render(view) =~ "Perimeter added to the chain"
  end

  test "adding a signature without a gate route adds a detached chain root", %{
    conn: conn,
    character: character
  } do
    {mask, map, _home} = setup_with_system(%{character: character}, "J150321")

    {:ok, _jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0},
      %{solar_system_id: 30_001_385, name: "Rancer", security: 0.3}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Rancer")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    assert render(view) =~ "sig-modal"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "RAN-001", "kind" => "signature", "site_type" => "unknown"}
    })

    rancer = Mapping.get_system_by_solar(mask.id, 30_001_385)
    assert rancer
    assert rancer.detached
    assert Mapping.list_connections(mask.id) == []
    assert [%Mapping.Signature{sig_id: "RAN-001"}] = Mapping.list_signatures(rancer.id)
    assert render(view) =~ "Rancer added to the chain"
  end

  test "pasting scans on a named system works with an empty chain", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.ensure_personal_mask(character)

    seed_catalog([%{solar_system_id: 30_000_142, name: "Jita", security: 0.9}])

    {:ok, view, _html} = live(login(conn, character), ~p"/Jita")

    view
    |> render_click("global-paste", %{
      "text" => "JIT-001\tCosmic Signature\tSerpentis Frigate Den"
    })

    html = render(view)
    refute html =~ "Select a system first"

    jita = Mapping.get_system_by_solar(mask.id, 30_000_142)
    assert jita
    assert jita.detached
    assert [%Mapping.Signature{sig_id: "JIT-001"}] = Mapping.list_signatures(jita.id)
  end

  test "signatures can be added to an off-chain wormhole system", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _home} = setup_with_system(%{character: character}, "J150321")

    seed_catalog([%{solar_system_id: 31_001_663, name: "J231710", security: -1.0}])

    {:ok, view, _html} = live(login(conn, character), ~p"/J231710")

    assert has_element?(view, "#system-add-to-chain")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    assert render(view) =~ "sig-modal"

    view
    |> element("#sig-modal form[phx-submit='save-signature']")
    |> render_submit(%{
      "sig" => %{"sig_id" => "WHS-001", "kind" => "signature", "site_type" => "unknown"}
    })

    j231710 = Mapping.get_system_by_solar(mask.id, 31_001_663)
    assert j231710
    assert j231710.detached
    assert [%Mapping.Signature{sig_id: "WHS-001"}] = Mapping.list_signatures(j231710.id)

    view
    |> render_click("global-paste", %{
      "text" => "WHS-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    html = render(view)
    refute html =~ "Select a system first"
    assert html =~ "WHS-002"
    assert Enum.any?(Mapping.list_signatures(j231710.id), &(&1.sig_id == "WHS-002"))
  end

  test "gate signatures are excluded from paste stale deletion", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, _old} =
      Mapping.create_signature(system, %{sig_id: "OLD-001", site_type: "combat"}, character)

    {:ok, _gate} =
      Mapping.create_signature(
        system,
        %{sig_id: "GATE-1", site_type: "gate", type_name: "Jita"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    html = render(view)
    assert html =~ "1 missing from paste"
    assert html =~ "OLD-001"
    refute html =~ "GATE-1"

    view
    |> element("#stale-toast button[phx-click='delete-stale']")
    |> render_click()

    signatures = Mapping.list_signatures(system.id)
    refute Enum.any?(signatures, &(&1.sig_id == "OLD-001"))
    assert Enum.any?(signatures, &(&1.sig_id == "GATE-1"))
  end

  test "stale toast only appears for valid pastes with missing signatures", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.create_signature(system, %{sig_id: "OLD-001"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    assert render(view) =~ "stale-toast"

    view
    |> render_click("global-paste", %{
      "text" =>
        "OLD-001\tCosmic Signature\tSerpentis Frigate Den\nNEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    refute render(view) =~ "stale-toast"

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    assert render(view) =~ "stale-toast"

    view
    |> render_click("global-paste", %{"text" => "nothing to see here"})

    refute render(view) =~ "stale-toast"
  end

  defp wormholes(system_id) do
    system_id
    |> Mapping.list_signatures()
    |> Enum.filter(&(&1.site_type == "wormhole"))
  end
end
