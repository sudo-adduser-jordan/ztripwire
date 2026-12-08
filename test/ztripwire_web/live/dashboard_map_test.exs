defmodule ZtripwireWeb.Dashboard.MapTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "a rejected page background is not applied", %{conn: conn, character: character} do
    {:ok, view, _html} = conn |> login(character) |> live(~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})

    form = element(view, ~s|#settings-widget form[phx-change="background-image"]|)

    html = render_change(form, %{background: "https://cdn.test/bg.png"})
    assert html =~ ~s|src="https://cdn.test/bg.png"|
    assert html =~ ~s|data-custom-image="true"|

    html = render_change(form, %{background: "https://cdn.test/x');color:red"})

    assert html =~ "cdn.test/bg.png"
    refute html =~ "cdn.test/x"
  end

  test "several characters in one system share the default badge and list both in the tooltip", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.create_mask(%{name: "Shared", kind: "custom"})
    {:ok, _} = Masks.add_membership(mask, character)
    {:ok, map} = Mapping.create_map(%{name: "Shared", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_001, name: "J150321"})

    {:ok, other} = Accounts.upsert_character(%{eve_id: 42_500, name: "Second Pilot"})

    conn =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id],
        "mask_id" => mask.id
      })

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: "Rifter",
        ship_type_id: 587
      )

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(other, map, system)
    render_click(view, "refresh-occupants", %{})

    other = Accounts.get_character(other.id)
    {:ok, _} = Accounts.update_character(other, %{tracked: true})
    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()

    assert map_html =~ ~s|href="https://images.evetech.net/characters/1/portrait?size=64"|
    refute map_html =~ ~s|href="https://images.evetech.net/characters/42000/portrait|
    assert has_element?(view, "#occupant-tips foreignobject", "Kariyo Astrien - Rifter")
    assert has_element?(view, "#occupant-tips foreignobject", "Second Pilot")
    assert map_html =~ ~r|>\s*2\s*</text>|
  end

  test "personal chains show every tracked account character as an occupant", %{
    conn: conn,
    character: character
  } do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_000_201,
        corporation_name: "Home Corp",
        owner_hash: "occupant-account"
      })

    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, mate} =
      Accounts.upsert_character(%{
        eve_id: 42_610,
        name: "Corp Mate",
        corporation_id: 98_000_201,
        corporation_name: "Home Corp",
        owner_hash: "occupant-account"
      })

    {:ok, _foreign} =
      Accounts.upsert_character(%{
        eve_id: 42_620,
        name: "Foreign Pilot",
        corporation_id: 98_000_202,
        corporation_name: "Foreign Corp",
        owner_hash: "foreign-account"
      })

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, mate.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(character, map, system)
    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(mate, map, system)

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    assert map_html =~ "Corp Mate"
    refute map_html =~ "Foreign Pilot"
  end

  test "toggling one character off hides only that character", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Accounts.upsert_character(%{eve_id: 42_611, name: "Second Account Pilot"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(character, map, system)
    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(other, map, system)

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    assert map_html =~ "Second Account Pilot"

    render_click(view, "toggle-character-tracked", %{"id" => to_string(other.id)})
    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    refute map_html =~ "Second Account Pilot"
  end

  test "tracked characters without an active dashboard do not show as occupants", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, watcher} =
      Accounts.upsert_character(%{eve_id: 42_630, name: "Idle Pilot"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(character, map, system)

    {:ok, _pid} =
      DynamicSupervisor.start_child(
        Ztripwire.Tracking.PollerSupervisor,
        {Ztripwire.Tracking.TestPresence,
         character: watcher, map: map, system: system, viewer?: false}
      )

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    refute map_html =~ "Idle Pilot"
  end

  test "the occupant tooltip fits a long ship name, hides slash names and prefers the type name",
       %{
         conn: conn,
         character: character
       } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    track_ship(character, map, system, "A Very Long Ship Name")
    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    [_, width] = Regex.run(~r/<foreignobject[^>]*width="([\d.]+)"/, map_html)
    {width, _rest} = Float.parse(width)

    assert width > 280.0

    track_ship(character, map, system, "/")
    render_click(view, "refresh-occupants", %{})

    html = view |> element("#map") |> render()
    assert html =~ "Kariyo Astrien"
    refute html =~ "Kariyo Astrien - /"

    send(
      view.pid,
      {:topbar_loaded, character.eve_id,
       %{
         tq_online: true,
         tq_players: 1000,
         current_system_name: "J150321",
         character_online: true,
         ship_type_id: 587,
         presences: %{
           character.eve_id => %{
             system_name: "J150321",
             online: true,
             ship_name: "u'ⁿ'",
             ship_type_id: 587,
             ship_type_name: "Rifter"
           }
         },
         now: DateTime.utc_now()
       }}
    )

    html = view |> element("#map") |> render()

    assert has_element?(view, "#occupant-tips foreignobject", "Kariyo Astrien - Rifter")
    refute html =~ "u'ⁿ'"
  end

  test "a corporation mask lists only corporation members on the map", %{
    conn: conn,
    character: character
  } do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_000_001,
        corporation_name: "Test Corp"
      })

    {:ok, corp_mask} = Masks.ensure_corporation_mask(character)
    {:ok, corp_map} = Mapping.create_map(%{name: "Corp Chain", mask_id: corp_mask.id})

    {:ok, corp_system} =
      Mapping.add_system_to_map(corp_map, %{solar_system_id: 1, name: "J150321"})

    {:ok, outsider} =
      Accounts.upsert_character(%{
        eve_id: 42_700,
        name: "Other Corp Pilot",
        corporation_id: 98_000_002,
        corporation_name: "Other Corp"
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(character, corp_map, corp_system)
    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(outsider, corp_map, corp_system)

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{corp_mask.id}"]|)
    |> render_click()

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    refute map_html =~ "Other Corp Pilot"
  end

  test "the occupant tooltip renders below the node with the geometry the map hook places it from",
       %{
         conn: conn,
         character: character
       } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    on_exit(fn -> Ztripwire.Tracking.stop_poller(character) end)

    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: "Rifter",
        ship_type_id: 587
      )

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "data-occupant-tip"
    {nodes_at, _} = :binary.match(map_html, ~s(id="map-nodes"))
    {tips_at, _} = :binary.match(map_html, ~s(id="occupant-tips"))
    assert tips_at > nodes_at
    [_, y] = Regex.run(~r/<foreignobject[^>]*y="([-\d.]+)"/, map_html)
    assert y == "96.0"
    assert map_html =~ ~r/data-tip-node-x="[-\d.]+"/
    assert map_html =~ ~r/data-tip-node-y="[-\d.]+"/
    assert map_html =~ ~s(data-tip-node-w="156.0")
    assert map_html =~ ~s(data-tip-node-h="88.0")
    assert map_html =~ ~r/data-tip-w="\d+"/
    assert map_html =~ ~r/data-tip-h="\d+"/
    assert map_html =~ ~r/data-tip-badge-x="[-\d.]+"/
  end

  test "unknown placeholder nodes render empty fields and stay out of the system list", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, placeholder} = Mapping.add_unknown_system(map)

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, placeholder.id, %{hole_type: "N770"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    node = view |> element("#node-#{placeholder.id}") |> render()
    refute node =~ ~r/>\s*C[1-6]\s*</
    refute node =~ ~r/>\s*J\d+\s*</
    refute node =~ "Unstable Wormhole"

    container = view |> element("#system-container") |> render()
    refute container =~ ~s|Select system "|
  end

  test "clicking an unknown node opens the add signature dialog without selecting it", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, placeholder} = Mapping.add_unknown_system(map)

    {:ok, _, _} =
      Mapping.upsert_connection(map.mask_id, system.id, placeholder.id, %{hole_type: "N770"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    assert view |> element("#node-#{system.id}") |> render() =~ "fill-primary/30"
    refute view |> element("#node-#{placeholder.id}") |> render() =~ "fill-primary/30"

    view |> element("#node-#{placeholder.id}") |> render_click()

    html = render(view)
    assert html =~ "sig-modal"
    assert html =~ "Add Signature"
    assert html =~ "J150321 Side"
    assert view |> element("#topbar-system") |> render() =~ "J150321"

    assert view |> element("#node-#{system.id}") |> render() =~ "fill-primary/30"
    refute view |> element("#node-#{placeholder.id}") |> render() =~ "fill-primary/30"

    view
    |> element("#signature-form")
    |> render_submit(%{
      "sig" => %{"prefix" => "AAA", "number" => "111", "site_type" => "unknown"}
    })

    assert [signature] = Mapping.list_signatures(system.id)
    assert signature.sig_id == "AAA-111"
    assert [] = Mapping.list_signatures(placeholder.id)
  end

  test "loop connections keep their glow without drawing the closing edge", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, first, _} = Mapping.upsert_connection(map.mask_id, home.id, a.id)
    {:ok, second, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id)
    {:ok, closing, _} = Mapping.upsert_connection(map.mask_id, b.id, home.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    connections = Mapping.list_connections_with_endpoints(map.mask_id)
    assert [cycle_id] = Mapping.cycle_connection_ids(connections) |> MapSet.to_list()
    assert cycle_id == closing.id
    assert cycle_id > first.id and cycle_id > second.id

    refute has_element?(view, "#connection-#{cycle_id}")
    assert has_element?(view, "#connection-#{first.id}")
    assert has_element?(view, "#connection-#{second.id}")

    assert view |> element("#node-#{home.id}") |> render() =~ "6 4"
    assert view |> element("#node-#{b.id}") |> render() =~ "6 4"
    refute view |> element("#node-#{a.id}") |> render() =~ "6 4"
  end

  test "pasting a linking scan keeps the tree positions and only hints the loop", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: 1, home_name: "J150321"})

    {:ok, a} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, b} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})
    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 4, name: "J150324"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, a.id, %{hole_type: "N770"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, a.id, b.id, %{hole_type: "B274"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, b.id, jita.id, %{hole_type: "A641"})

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

    before = Map.new([home.id, a.id, b.id, jita.id], &{&1, Mapping.get_system!(&1)})

    render_patch(view, "/J150321")

    view
    |> render_click("global-paste", %{
      "text" => "TUV-679\tCosmic Signature\tUnstable Wormhole (M555)\t100.00%\t1.21 AU"
    })

    for id <- [home.id, a.id, b.id, jita.id] do
      system = Mapping.get_system!(id)
      assert {system.x, system.y} == {before[id].x, before[id].y}
    end

    link = Mapping.connection_between(map.mask_id, home.id, jita.id)
    assert %Mapping.MapConnection{} = link
    refute has_element?(view, "#connection-#{link.id}")

    assert view |> element("#node-#{home.id}") |> render() =~ "6 4"
    assert view |> element("#node-#{jita.id}") |> render() =~ "6 4"
    refute view |> element("#node-#{a.id}") |> render() =~ "6 4"
  end

  test "reset zoom notifies the map to reset its pan", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: 1, home_name: "J150321"})

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 880.0, y: 612.0})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|id="chain-map"|
    assert html =~ "J150321"

    view
    |> element("#chain-zoom-reset")
    |> render_click()

    systems = Mapping.list_chain_systems(map, true)
    {pan_x, pan_y} = Mapping.home_center(systems, map)

    assert_push_event(view, "reset-pan", %{x: x, y: y, zoom: zoom})
    assert_in_delta x, pan_x, 0.001
    assert_in_delta y, pan_y, 0.001
    assert_in_delta zoom, Mapping.default_zoom(), 0.001
  end

  test "reset zoom clears a scaled up map and reopens at the default zoom", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Settings.update(character, %{map_scale: 150})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#chain-zoom-reset")
    |> render_click()

    render(view)
    assert Settings.get(character).map_scale == 100

    assert_push_event(view, "reset-pan", %{zoom: zoom})
    assert_in_delta zoom, Mapping.default_zoom(), 0.001
  end

  test "reset zoom without a home pins the chain to the top and centers it", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#chain-zoom-reset")
    |> render_click()

    [system] = map.mask_id |> Mapping.list_systems()
    {node_w, _node_h} = Mapping.node_size()
    {view_w, _view_h} = Mapping.view_size()
    {system_x, system_y} = view_pos(map, system.id)

    assert_push_event(view, "reset-pan", %{x: x, y: y})
    assert_in_delta x, system_x + node_w / 2 - view_w / 2, 0.001
    assert_in_delta y, system_y - 40.0, 0.001
  end

  test "header lock button toggles server-side and yellows when locked", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|id="toggle-lock"|
    assert html =~ "hero-lock-open"

    view |> element("#toggle-lock") |> render_click()
    html = render(view)
    assert html =~ "hero-lock-closed"
    assert html =~ "text-active-accent"
    assert html =~ ~s|data-locked="true"|

    view |> element("#toggle-lock") |> render_click()
    assert render(view) =~ "hero-lock-open"
  end

  test "map renders toolbar and connections between systems", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|id="chain-map"|
    assert html =~ "Map"
    assert html =~ "connection-#{link.id}"
    assert html =~ "J150321"
    assert html =~ "J150322"

    render_patch(view, "/J150321")

    assert render(view) =~ "J150321"
  end

  test "map nodes show class above name with the saved wormhole name and signature below", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.update_system(system, %{sys_class: "C3"})

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _link, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, other.id, %{hole_type: "K162"})

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "AAA-111",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Waypoint (K162)"
        },
        character
      )

    {:ok, _view, html} = live(login(conn, character), ~p"/dashboard")

    root_html = node_html(html, system.id)
    child_html = node_html(html, other.id)

    {class_pos, _} = :binary.match(root_html, "C3")
    {name_pos, _} = :binary.match(root_html, "J150321")
    {sig_pos, _} = :binary.match(root_html, "Waypoint")
    assert class_pos < name_pos
    assert name_pos < sig_pos
    assert root_html =~ ~r/>\s*Waypoint\s*</
    assert child_html =~ "Waypoint - AAA"
    refute root_html =~ "AAA"
    refute child_html =~ "AAA-111"
    refute child_html =~ "K162"
  end

  test "unnamed wormhole signatures show only the signature letters on the child node", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _link, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, other.id, %{hole_type: "K162"})

    {:ok, _} =
      Mapping.create_signature(
        system,
        %{
          sig_id: "AAA-111",
          kind: "signature",
          site_type: "wormhole",
          type_name: "Unstable Wormhole (K162)"
        },
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    map_html = view |> element("#chain-map") |> render()
    root_html = node_html(map_html, system.id)
    child_html = node_html(map_html, other.id)

    refute root_html =~ "text-sm cursor-pointer hover:underline"
    assert child_html =~ "text-sm cursor-pointer hover:underline"
    assert child_html =~ ~r/>\s*AAA\s*</
    refute map_html =~ "Unstable Wormhole"
    refute map_html =~ "AAA-111"
  end

  test "the chain root shows no wormhole code and opens no signature modal", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id, home_name: home.name})

    {:ok, child} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _link, _new?} =
      Mapping.upsert_connection(map.mask_id, home.id, child.id, %{hole_type: "H900"})

    {:ok, _} =
      Mapping.create_signature(
        home,
        %{sig_id: "SIA-756", kind: "signature", site_type: "wormhole", type_name: "H900"},
        character
      )

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    root_html = node_html(html, home.id)
    child_html = node_html(html, child.id)

    refute root_html =~ "open-node-signature"
    refute root_html =~ "SIA"
    refute root_html =~ "H900"
    assert child_html =~ ~r/>\s*SIA\s*</

    view |> element("#node-#{home.id}") |> render_click()
    refute render(view) =~ "sig-modal"
  end

  test "clicking a node's signature opens that signature in the editor", %{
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
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Lost Hub (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute render(view) =~ "sig-modal"

    view
    |> element(
      "#chain-map text[phx-click='open-node-signature']",
      "Lost Hub - ABC"
    )
    |> render_click()

    html = render(view)
    assert html =~ "sig-modal"
    assert html =~ "Edit Signature"
    assert html =~ ~s|name="sig[prefix]" value="ABC"|
    assert html =~ ~s|name="sig[number]" value="123"|
    assert html =~ ~s|name="sig[leads_to]"|
    assert view |> element("#sig-modal button[phx-click='delete-signature']") |> has_element?()
    assert Mapping.get_signature!(sig.id).sig_id == "ABC-123"
  end

  test "the chain root node cannot open its signature from the map", %{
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
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Lost Hub (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    root_html = node_html(render(view), system.id)
    assert root_html =~ "Lost Hub"
    refute root_html =~ "open-node-signature"
    refute render(view) =~ "Edit Signature"
    assert Mapping.get_signature!(sig.id).sig_id == "ABC-123"
  end

  test "clicking a node name selects and patches the system without opening the editor", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute view |> element("#chain-map") |> render() =~ "open-node-signature"

    view |> element("#node-#{system.id}") |> render_click()

    assert_patch(view, "/J150321")
    refute render(view) =~ "sig-modal"
  end

  test "nodes whose hole has no scanned signature have no signature line", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, unknown} = Mapping.add_unknown_system(map)

    {:ok, _connection, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, unknown.id, %{hole_type: "K162"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    map_html = view |> element("#chain-map") |> render()
    refute map_html =~ ~r/<text[^>]*phx-click="open-node-signature"/
    refute map_html =~ "ABC-123"
  end

  test "unlabelled wormhole footers follow their paired signature", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{home_solar_system_id: home.solar_system_id, home_name: home.name})

    {:ok, joamma} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_004_086, name: "Joamma"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, joamma.id)

    {:ok, _} =
      Mapping.create_signature(
        home,
        %{sig_id: "BGF-010", site_type: "wormhole", type_name: "????"},
        character
      )

    for system <- [home, joamma] do
      {:ok, _} =
        Mapping.create_signature(
          system,
          %{sig_id: "OXX-600", site_type: "wormhole"},
          character
        )
    end

    Mapping.ensure_unknown_nodes(home)

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    [unknown] = Enum.filter(Mapping.list_systems(map.mask_id), & &1.unknown)

    assert has_element?(view, "#node-#{unknown.id}")
    assert node_html(html, unknown.id) =~ ~r/>\s*BGF\s*</
    assert node_html(html, joamma.id) =~ ~r/>\s*OXX\s*</
    refute node_html(html, joamma.id) =~ ~r/>\s*BGF\s*</
  end

  test "edit modals are draggable, undimmed and replace each other", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#signatures button[phx-click='open-add']")
    |> render_click()

    sig_modal = view |> element("#sig-modal") |> render()
    assert sig_modal =~ "<dialog"
    assert sig_modal =~ ~s|popover="manual"|
    assert sig_modal =~ "data-overlay"
    assert sig_modal =~ "edit-overlay"
    assert sig_modal =~ ~s|data-close-event="close-sig-modal"|
    assert sig_modal =~ ~s|phx-hook="DraggableModal"|
    refute sig_modal =~ "modal-backdrop"

    view |> element("#map-edit") |> render_click()

    map_modal = view |> element("#map-modal") |> render()
    assert map_modal =~ "<dialog"
    assert map_modal =~ "edit-overlay"
    assert map_modal =~ ~s|popover="manual"|
    assert map_modal =~ ~s|data-close-event="close-map-modal"|
    assert map_modal =~ ~s|phx-hook="DraggableModal"|
    refute map_modal =~ "modal-backdrop"
    refute render(view) =~ "sig-modal"
  end

  test "j-space nodes show static badges on the bottom edge", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.update_system(system, %{sys_class: "C1"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    html = render(view)
    assert html =~ "Static wormhole: HS"
    assert html =~ "Statics"
  end

  test "chain nodes show real wormhole class, effect and static destinations", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _system} = setup_with_system(%{character: character}, "Jita")
    {:ok, _} = Mapping.add_system_to_map(map, %{solar_system_id: 31_001_663, name: "J231710"})

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ "System effect: Magnetar"

    map_html = view |> element("#chain-map") |> render()
    assert map_html =~ ~r/>\s*C3\s*<title>Static C247 to C3/
    assert map_html =~ ~r/>\s*C5\s*<title>Static H900 to C5/
    refute map_html =~ ~r/>\s*C247\s*</
    refute map_html =~ ~r/>\s*H900\s*</
    assert map_html =~ "C4"

    assert map_html =~
             ~r/fill-base-200[^>]*><\/rect><svg[^>]*x="20" y="20"[^>]*data-effect="Magnetar"/
  end

  test "static badges wrap under the node when a system has many statics", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _system} = setup_with_system(%{character: character}, "Jita")

    {:ok, _} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_001, name: "Sentinel MZ"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    map_html = view |> element("#chain-map") |> render()

    for class <- ~w(C1 C2 C3 C4 C5 C6) do
      assert map_html =~ ~r/>\s*#{class}\s*<title>Static /
    end

    assert map_html =~ "translate(20, 80.0)"
    assert map_html =~ "translate(20, 100.0)"
    assert map_html =~ "translate(50, 100.0)"
  end

  test "clicking the star favorites the system and turns all stars yellow", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    refute render(view) =~ "hero-star-solid"

    view
    |> element("#system-favorite")
    |> render_click()

    html = render(view)
    assert html =~ "hero-star-solid"
    assert html =~ "text-active-accent"
    assert Mapping.get_system!(system.id).favorite

    assert render(view) =~ "favorites-list"

    view
    |> element("#show-favorite")
    |> render_click()

    html = render(view)
    assert html =~ "hero-star-solid"
    assert Mapping.get_system!(system.id).favorite
    assert view |> element("#topbar-system") |> render() =~ ~s|href="/J150321"|
  end

  test "the topbar system name opens the favorites menu", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_142]})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    topbar = view |> element("#topbar-system") |> render()
    assert topbar =~ ~s|id="topbar-favorites"|
    assert topbar =~ ~s|href="/Jita"|
    assert topbar =~ "Jita"
    refute topbar =~ "No favorites yet"

    assert view |> element("#favorites-list-menu") |> render() =~ ~s|href="/Jita"|
  end

  test "the topbar favorites menu shows an empty state", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert view |> element("#topbar-system") |> render() =~ "No favorites yet"
  end

  test "show favorite renders gate-linked leaves with jump counts without touching the chain", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    seed_gates([{1, 30_000_142}])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_142]})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute render(view) =~ ~s(data-favorite="true")

    view |> element("#show-favorite") |> render_click()

    html = view |> element("#chain-map") |> render()
    assert html =~ ~s(data-favorite="true")
    assert html =~ "Jita"
    assert html =~ "1 from Perimeter"

    assert Settings.get(character).show_favorites
    assert Mapping.list_systems(mask.id) |> Enum.map(& &1.solar_system_id) == [1]

    {:ok, reloaded, _html} = live(login(conn, character), ~p"/dashboard")
    assert reloaded |> element("#chain-map") |> render() =~ ~s(data-favorite="true")

    view |> element("#show-favorite") |> render_click()

    refute render(view) =~ ~s(data-favorite="true")
  end

  test "toggling favorite routes recenters on the home system without resetting the zoom", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.ensure_personal_mask(character)

    {:ok, map} =
      Mapping.create_map(%{
        name: "Home",
        mask_id: mask.id,
        home_solar_system_id: 31_000_001,
        home_name: "J150321"
      })

    {:ok, home} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_001, name: "J150321"})

    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, jita.id, %{hole_type: "K162"})

    seed_catalog([
      %{solar_system_id: 31_000_001, name: "J150321", security: nil},
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_144], map_scale: 150})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#show-favorite") |> render_click()

    assert_push_event(view, "center-home", %{id: id})
    assert id == home.id
    refute_push_event(view, "reset-pan", %{})
    assert Settings.get(character).map_scale == 150
  end

  test "favorite leaves hang off every k-space chain system", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.ensure_personal_mask(character)

    {:ok, map} =
      Mapping.create_map(%{
        name: "Home",
        mask_id: mask.id,
        home_solar_system_id: 31_000_001,
        home_name: "J150321"
      })

    {:ok, home} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_001, name: "J150321"})

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    {:ok, amarr} =
      Mapping.add_system_to_map(map, %{solar_system_id: 30_002_187, name: "Amarr"})

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, jita.id, %{hole_type: "K162"})
    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, jita.id, amarr.id, %{hole_type: "K162"})

    seed_catalog([
      %{solar_system_id: 31_000_001, name: "J150321", security: nil},
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_002_187, name: "Amarr", security: 1.0},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0},
      %{solar_system_id: 30_000_138, name: "Ikuchi", security: 0.6}
    ])

    seed_gates([
      {30_000_142, 30_000_144},
      {30_002_187, 30_000_138},
      {30_000_138, 30_000_144}
    ])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_144]})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#show-favorite") |> render_click()

    html = view |> element("#chain-map") |> render()

    assert html =~ "1 from Jita"
    assert html =~ "2 from Amarr"

    favorite_edges = view |> element("#map-favorite-edges") |> render()
    assert favorite_edges =~ "--class-ink: #9aa4b2"
    refute favorite_edges =~ "#50D25A"

    positions = Mapping.view_positions(map)
    {_jita_x, jita_y} = Map.fetch!(positions, jita.id)
    {_home_x, home_y} = Map.fetch!(positions, home.id)
    assert home_y < jita_y
    assert render(view) =~ ~r/data-guide-y="#{home_y + 44.0}"[^>]*>\s*0\s*</
  end

  test "clicking a favorite leaf selects the off-chain system", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    seed_gates([{1, 30_000_142}])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_142]})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#show-favorite") |> render_click()
    view |> element("#favorite-node--1") |> render_click()

    html = render(view)
    assert html =~ "Jita"
    assert has_element?(view, "#system-favorite")
    assert view |> element("#favorite-node--1") |> render() =~ "fill-primary/30"
  end

  test "favoriting an off-chain system stores it without adding a chain row", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Jita")

    assert has_element?(view, "#system-favorite")
    view |> element("#system-favorite") |> render_click()
    render(view)

    assert Settings.get(character).favorite_systems == [30_000_142]
    assert Mapping.list_systems(mask.id) |> Enum.map(& &1.solar_system_id) == [1]
  end

  test "favorites stop at ten systems", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    favorites = [system.solar_system_id | Enum.map(1..9, &(30_100_000 + &1))]

    {:ok, _} = Settings.update(character, %{favorite_systems: favorites})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/Perimeter")
    assert render(view) =~ "hero-star-solid"

    view |> element("#system-favorite") |> render_click()
    render(view)

    assert Enum.sort(Settings.get(character).favorite_systems) ==
             Enum.sort(Enum.drop(favorites, 1))

    refute render(view) =~ "hero-star-solid"

    view |> element("#system-favorite") |> render_click()
    render(view)

    assert Enum.sort(Settings.get(character).favorite_systems) == Enum.sort(favorites)

    render_patch(view, "/Jita")
    view |> element("#system-favorite") |> render_click()

    assert render(view) =~ "Favorites are limited to 10 systems"
    assert Enum.sort(Settings.get(character).favorite_systems) == Enum.sort(favorites)
    refute 30_000_142 in Settings.get(character).favorite_systems
  end

  test "keeps the favorite leaves when the chain is unchanged", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "Perimeter")

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 1, name: "Perimeter", security: 0.5}
    ])

    seed_gates([{1, 30_000_142}])

    {:ok, _} = Settings.update(character, %{favorite_systems: [30_000_142]})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#show-favorite") |> render_click()
    assert view |> element("#chain-map") |> render() =~ "1 from Perimeter"

    Gates.clear()
    on_exit(fn -> Gates.clear() end)

    open_settings(view)

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{"layout" => "bottom"})

    assert Settings.get(character).map_layout == "bottom"
    assert view |> element("#chain-map") |> render() =~ "1 from Perimeter"
  end

  test "favorites persist across masks", %{conn: conn, character: character} do
    {mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other_mask} = Masks.create_mask(%{name: "Favorites", kind: "custom"})
    {:ok, _} = Masks.add_membership(other_mask, character)
    {:ok, other_map} = Mapping.create_map(%{name: "Home", mask_id: other_mask.id})

    {:ok, other_system} =
      Mapping.add_system_to_map(other_map, %{
        solar_system_id: system.solar_system_id,
        name: system.name
      })

    personal_session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "mask_id" => mask.id
      })

    other_session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "mask_id" => other_mask.id
      })

    {:ok, view, _html} = live(personal_session, ~p"/dashboard")

    render_patch(view, "/J150321")
    view |> element("#system-favorite") |> render_click()

    assert render(view) =~ "hero-star-solid"
    assert Settings.get(character).favorite_systems == [system.solar_system_id]
    refute Mapping.get_system!(other_system.id).favorite

    {:ok, other_view, _html} = live(other_session, ~p"/dashboard")

    render_patch(other_view, "/J150321")
    assert render(other_view) =~ "hero-star-solid"
    refute Mapping.get_system!(other_system.id).favorite

    other_view |> element("#system-favorite") |> render_click()
    refute render(other_view) =~ "hero-star-solid"
    assert Settings.get(character).favorite_systems == []

    {:ok, personal_view, _html} = live(personal_session, ~p"/dashboard")

    render_patch(personal_view, "/J150321")
    refute render(personal_view) =~ "hero-star-solid"
  end

  test "an off-chain k-space url opens its statistics without a chain node", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _hole} = setup_with_system(%{character: character}, "J150321")

    {:ok, _jita} =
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

    {:ok, view, _html} = live(login(conn, character), ~p"/Perimeter")

    assert view |> element("#system-container") |> render() =~ "Perimeter"
    assert view |> element("#topbar-system") |> render() =~ "Perimeter"
    assert length(Mapping.list_systems(map.mask_id)) == 2
  end

  test "default layout arranges the tree from the top", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 0.0, y: 300.0})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{"layout" => "default"})

    assert elem(view_pos(map, system.id), 1) == 60.0
    assert elem(view_pos(map, other.id), 1) == 220.0
    assert Settings.get(character).map_layout == "top"
  end

  test "map settings toggles jump lines and node badges", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _} = Mapping.update_system(system, %{sys_class: "C1"})

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|id="map-edges"|
    assert html =~ "Static wormhole:"

    open_settings(view)

    html =
      view
      |> element("#toggle-jump-lines")
      |> render_click()

    refute html =~ ~s|id="map-edges"|

    html =
      view
      |> element("#toggle-node-badges")
      |> render_click()

    refute html =~ "Static wormhole:"
    refute Settings.get(character).show_jump_lines
    refute Settings.get(character).show_node_badges
  end

  test "map settings redraw the map with the chosen weight, spacing, corners, backdrop and scale",
       %{
         conn: conn,
         character: character
       } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _link, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, other.id, %{hole_type: "B274"})

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert elem(view_pos(map, other.id), 1) == 220.0
    assert html =~ ~s|rx="44.0"|

    open_settings(view)

    html =
      view
      |> element(~s|#settings-widget form[phx-change="line-weight"]|)
      |> render_change(%{weight: "4"})

    assert html =~ ~s|stroke-width="5"|
    assert Settings.get(character).line_weight == 4

    view
    |> element(~s|#settings-widget form[phx-change="node-spacing"]|)
    |> render_change(%{spacing: "200"})

    assert elem(view_pos(map, other.id), 1) == 380.0
    assert Settings.get(character).node_spacing == 200

    html =
      view
      |> element(~s|#settings-widget form[phx-change="node-roundness"]|)
      |> render_change(%{roundness: "square"})

    assert html =~ ~s|rx="0.0"|
    assert Settings.get(character).node_roundness == "square"

    html =
      view
      |> element(~s|#settings-widget form[phx-change="node-roundness"]|)
      |> render_change(%{roundness: "rounded"})

    assert html =~ ~s|rx="22.0"|
    assert Settings.get(character).node_roundness == "rounded"

    html =
      view
      |> element(~s|#settings-widget form[phx-change="background-image"]|)
      |> render_change(%{background: "https://example.com/background.jpg"})

    assert html =~ ~s|src="https://example.com/background.jpg"|
    assert Settings.get(character).background_image == "https://example.com/background.jpg"

    view
    |> element(~s|#settings-widget form[phx-change="map-scale"]|)
    |> render_change(%{scale: "150"})

    assert_push_event(view, "map-zoom", %{zoom: 1.5})
    assert Settings.get(character).map_scale == 150

    view
    |> element(~s|#settings-widget form[phx-change="map-scale"]|)
    |> render_change(%{scale: "250"})

    assert_push_event(view, "map-zoom", %{zoom: 2.0})
    assert Settings.get(character).map_scale == 200
  end

  test "map settings restore defaults resets every map control", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    assert {:ok, _} =
             Settings.update(character, %{
               map_layout: "bottom",
               map_scale: 150,
               node_spacing: 200,
               node_roundness: "square",
               line_weight: 4,
               show_row_guides: false,
               show_row_counts: false,
               show_jump_lines: false,
               show_line_glow: false,
               show_node_badges: false,
               background_image: "https://example.com/background.jpg"
             })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)

    assert has_element?(view, "#reset-map-settings")

    html = view |> element("#reset-map-settings") |> render_click()

    settings = Settings.get(character)
    assert settings.map_layout == "top"
    assert settings.map_scale == 100
    assert settings.node_spacing == 100
    assert settings.node_roundness == "oval"
    assert settings.line_weight == 2
    assert settings.show_row_guides
    assert settings.show_row_counts
    assert settings.show_jump_lines
    assert settings.show_line_glow
    assert settings.show_node_badges
    assert settings.background_image == nil

    refute has_element?(view, "#page-background img")
    assert has_element?(view, "#page-background[data-custom-image='false']")
    assert html =~ ~s|rx="44.0"|
    assert elem(view_pos(map, other.id), 1) == 220.0
    assert_push_event(view, "reset-pan", %{zoom: 0.512, force: true})
  end

  test "map settings restore defaults works while the map is locked", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    assert {:ok, _} =
             Settings.update(character, %{
               map_layout: "bottom",
               node_spacing: 200,
               map_scale: 150,
               background_image: "https://example.com/background.jpg"
             })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#toggle-lock") |> render_click()
    assert render(view) =~ ~s|data-locked="true"|

    open_settings(view)
    view |> element("#reset-map-settings") |> render_click()

    settings = Settings.get(character)
    assert settings.map_layout == "top"
    assert settings.node_spacing == 100
    assert settings.map_scale == 100
    assert settings.background_image == nil
    assert render(view) =~ ~s|data-locked="true"|
    assert_push_event(view, "reset-pan", %{zoom: 0.512, force: true})
  end

  test "refresh-thera requires the Include Thera chain setting", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    html = view |> element("#refresh-thera") |> render_click()

    assert html =~ "Enable Include Thera chain first"
    refute Mapping.get_system_by_solar(mask.id, Mapping.thera_solar_system_id())
  end

  test "known space reveals detached chains at level 0", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: 1, home_name: "J150321"})

    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, detached} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})
    {:ok, lone} = Mapping.add_system_to_map(map, %{solar_system_id: 4, name: "J150324"})

    {:ok, _} =
      Mapping.create_signature(detached, %{sig_id: "DET-001", site_type: "unknown"}, character)

    {:ok, _} =
      Mapping.create_signature(lone, %{sig_id: "LNE-001", site_type: "unknown"}, character)

    {:ok, _} =
      Mapping.create_signature(child, %{sig_id: "CHD-001", site_type: "unknown"}, character)

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id, %{hole_type: "ABC"})

    hidden_at = DateTime.utc_now() |> DateTime.truncate(:second)
    {:ok, _} = Mapping.update_system(detached, %{hidden_at: hidden_at})
    {:ok, _} = Mapping.update_system(lone, %{hidden_at: hidden_at})

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    refute html =~ "J150323"
    refute html =~ "J150324"

    view |> element("#map-edit") |> render_click()

    assert render(view) =~ "Known space"

    view
    |> element("#map-modal form[phx-submit='save-map-settings']")
    |> render_submit(%{"map" => %{"home" => "J150321", "show_all" => "true"}})

    html = render(view)
    assert html =~ "J150323"
    assert html =~ "J150324"
    assert Settings.get(character).show_all

    assert elem(view_pos(map, home.id), 1) == 60.0
    assert elem(view_pos(map, child.id), 1) == 220.0
    assert elem(view_pos(map, detached.id), 1) == 60.0
    assert elem(view_pos(map, lone.id), 1) == 60.0

    xs = Enum.map([home, detached, lone], &elem(view_pos(map, &1.id), 0))
    assert xs == Enum.uniq(xs)
  end

  test "the edit map modal renames the map and rejects a blank name", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()

    view
    |> element("#map-modal form[phx-submit='save-map-settings']")
    |> render_submit(%{"map" => %{"name" => "   ", "home" => "J150321"}})

    assert render(view) =~ "name can&#39;t be blank"
    assert has_element?(view, "#map-modal")
    assert Mapping.get_map!(map.id).name == "Home"

    view
    |> element("#map-modal form[phx-submit='save-map-settings']")
    |> render_submit(%{"map" => %{"name" => "Rolling Hole", "home" => "J150321"}})

    assert Mapping.get_map!(map.id).name == "Rolling Hole"

    html = render(view)
    assert html =~ "Map saved"
    refute has_element?(view, "#map-modal")
    assert has_element?(view, "#chainTabs button[title='Rolling Hole']")

    view |> element("#map-edit") |> render_click()

    assert has_element?(
             view,
             "#map-modal input[name='map[name]'][value='Rolling Hole']"
           )
  end

  test "a new tab shares the mask chain and gets its own layout", %{
    conn: conn,
    character: character
  } do
    {mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: system.solar_system_id,
        home_name: system.name
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#newTab") |> render_click()

    assert has_element?(view, "#chainTabs button[title='Chain 2']")
    assert render(view) =~ "J150321"

    second = mask.id |> Mapping.list_maps_for_mask() |> List.last()
    assert second.id != map.id
    assert Enum.any?(Mapping.list_systems(second.mask_id), &(&1.id == system.id))
    assert Map.has_key?(Mapping.view_positions(second), system.id)
    assert Map.has_key?(Mapping.view_positions(map), system.id)
  end

  test "map tabs dropdown lists maps and the add action", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _second} = Mapping.create_map(%{name: "Chain 2", mask_id: mask.id})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#map-tabs-menu summary[aria-label='Map tabs']")
    assert has_element?(view, "#map-tabs-menu button[title='Home'] span.badge", "Home")
    assert has_element?(view, "#map-tabs-menu button[title='Chain 2'] span.badge", "Chain 2")

    assert has_element?(
             view,
             "#map-tabs-menu button[phx-click='new-map'] span.badge",
             "Add a tab"
           )

    refute has_element?(view, "#map-tabs-menu hr")
    assert has_element?(view, "span.badge[title='Home'][class~='sm:hidden']")
    assert has_element?(view, "#chain-zoom-level", "100%")
    assert has_element?(view, "#chain-zoom-reset.hidden")
  end

  test "the edit map modal deletes the selected map and opens the next one", %{
    conn: conn,
    character: character
  } do
    {mask, first, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, second} = Mapping.create_map(%{name: "Chain 2", mask_id: mask.id})
    {:ok, other} = Mapping.add_system_to_map(second, %{solar_system_id: 2, name: "J150322"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    assert has_element?(view, "#map-modal #delete-map")

    view |> element("#map-modal #delete-map") |> render_click()

    assert [remaining] = Mapping.list_maps_for_mask(mask.id)
    assert remaining.id == second.id
    assert Mapping.get_system(system.id)
    assert Mapping.get_system(other.id)

    html = render(view)
    assert html =~ "Deleted #{first.name}"
    refute has_element?(view, "#map-modal")
    refute has_element?(view, "#chainTabs button[title='#{first.name}']")
    assert has_element?(view, "#chainTabs button[title='Chain 2']")
    assert html =~ "J150322"
  end

  test "deleting a map that is not selected keeps the current map open", %{
    conn: conn,
    character: character
  } do
    {mask, map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, spare} = Mapping.create_map(%{name: "Chain 2", mask_id: mask.id})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    view |> element("#chainTabs button[title='Chain 2']") |> render_click()
    view |> element("#map-edit") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    assert [remaining] = Mapping.list_maps_for_mask(mask.id)
    assert remaining.id == map.id
    refute Enum.any?(Mapping.list_maps_for_mask(mask.id), &(&1.id == spare.id))

    html = render(view)
    assert html =~ "Deleted Chain 2"
    assert html =~ "J150321"
    assert Mapping.get_system(system.id)
  end

  test "deleting the only map restores an empty Home map", %{
    conn: conn,
    character: character
  } do
    {mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    assert [restored] = Mapping.list_maps_for_mask(mask.id)
    assert restored.id != map.id
    assert restored.name == "Home"
    assert Mapping.list_systems(restored.mask_id) == []

    html = render(view)
    assert html =~ "Deleted Home"
    assert has_element?(view, "#chainTabs button[title='Home']")
  end

  test "a locked map refuses to delete itself", %{conn: conn, character: character} do
    {mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    view |> element("#toggle-lock") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    assert [remaining] = Mapping.list_maps_for_mask(mask.id)
    assert remaining.id == map.id
    assert render(view) =~ "Map is locked"
  end

  test "known space only reveals scanned or occupied systems", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, orphan} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})
    {:ok, scanned} = Mapping.add_system_to_map(map, %{solar_system_id: 4, name: "J150324"})

    {:ok, _} =
      Mapping.create_signature(scanned, %{sig_id: "SCN-001", site_type: "unknown"}, character)

    {:ok, _, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id)

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ "J150321"
    assert html =~ "J150322"
    assert has_element?(view, "#node-#{home.id}")
    assert has_element?(view, "#node-#{child.id}")
    refute has_element?(view, "#node-#{orphan.id}")

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, all_view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(all_view, "#node-#{home.id}")
    assert has_element?(all_view, "#node-#{child.id}")
    assert has_element?(all_view, "#node-#{scanned.id}")
    refute has_element?(all_view, "#node-#{orphan.id}")
  end

  test "known space keeps a signatureless system while a character is visible in it", %{
    conn: conn,
    character: character
  } do
    {mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, jita} = Mapping.add_system_to_map(map, %{solar_system_id: 30_000_142, name: "Jita"})

    Ztripwire.Tracking.Presence.put(character.eve_id, %{
      solar_system_id: 30_000_142,
      system_name: "Jita",
      character_on_chain: true
    })

    Ztripwire.Tracking.Presence.add_viewer(character.eve_id, self(), %{
      mask_id: mask.id,
      map_id: map.id
    })

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    assert has_element?(view, "#node-#{jita.id}")

    view
    |> element(
      "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}']"
    )
    |> render_click()

    refute has_element?(view, "#node-#{jita.id}")

    {:ok, hidden_view, _html} = live(login(conn, character), ~p"/dashboard")
    refute has_element?(hidden_view, "#node-#{jita.id}")
  end

  test "known space shows other added characters' systems without storing them", %{
    conn: conn,
    character: character
  } do
    {mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, other} = Accounts.upsert_character(%{eve_id: 42_500, name: "Alt Pilot"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    Ztripwire.Tracking.Presence.put(other.eve_id, %{
      solar_system_id: 31_000_777,
      system_name: "J150777",
      character_on_chain: true
    })

    Ztripwire.Tracking.Presence.add_viewer(other.eve_id, self(), %{
      mask_id: mask.id,
      map_id: map.id
    })

    {:ok, _view, html} = live(session, ~p"/dashboard")

    refute html =~ "J150777"

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, all_view, html} = live(session, ~p"/dashboard")

    assert html =~ "J150777"
    assert has_element?(all_view, "#node--31000777[data-ephemeral='true']")

    all_view |> element("#node--31000777") |> render_click()

    assert all_view |> element("#node--31000777") |> render() =~ "fill-primary/30"

    render_click(all_view, "refresh-occupants", %{})

    assert has_element?(all_view, "#occupant-tip--31000777")
    assert has_element?(all_view, "#occupant-tips foreignobject", "Alt Pilot")
    refute Mapping.get_system_by_solar(mask.id, 31_000_777)

    assert render_click(all_view, "switch-map", %{"id" => to_string(map.id)}) =~ "J150777"
  end

  test "known space drops a detached system with no signatures or occupants", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, stale} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_999,
        name: "J150999",
        detached: true
      })

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute has_element?(view, "#node-#{stale.id}")
    assert Mapping.get_system(stale.id) == nil
  end

  test "a detached system with a signature or a linked gate peer stays on the map", %{
    conn: conn,
    character: character
  } do
    {mask, map, home} = setup_with_system(%{character: character}, "J150321")

    {:ok, map} =
      Mapping.update_map(map, %{
        home_solar_system_id: home.solar_system_id,
        home_name: home.name
      })

    {:ok, scanned} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_997,
        name: "J150997",
        detached: true
      })

    {:ok, peer} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_998,
        name: "J150998",
        detached: true
      })

    {:ok, _} =
      Mapping.create_signature(
        scanned,
        %{sig_id: "DET-997", site_type: "wormhole", type_name: "K162"},
        character
      )

    {:ok, _, _} =
      Mapping.upsert_connection(mask.id, scanned.id, peer.id, %{
        hole_type: Mapping.gate_hole_type(),
        source: "gate"
      })

    {:ok, _} = Settings.update(character, %{show_all: true})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#node-#{scanned.id}")
    assert has_element?(view, "#node-#{peer.id}")
  end

  test "layout reloads connections so edges follow the new node positions", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, link, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{layout: "bottom"})

    {_home_x, home_y} = view_pos(map, home.id)
    {child_x, child_y} = view_pos(map, child.id)

    path = view |> element("#connection-#{link.id}") |> render()
    {node_w, node_h} = Mapping.node_size()

    assert path =~ "M #{child_x + node_w / 2} #{child_y + node_h}"
    assert path =~ "V #{home_y}"
  end

  test "vertical layouts always join the bottom edge to the top edge", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    children =
      for solar <- 2..6 do
        {:ok, child} =
          Mapping.add_system_to_map(map, %{solar_system_id: solar, name: "J1503#{solar}0"})

        {:ok, link, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id)
        {child, link}
      end

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {home_x, home_y} = view_pos(map, home.id)
    {far, link} = List.last(children)
    {child_x, child_y} = view_pos(map, far.id)
    {node_w, node_h} = Mapping.node_size()

    assert abs(child_x - home_x) > node_w

    path = view |> element("#connection-#{link.id}") |> render()

    assert path =~ "M #{home_x + node_w / 2} #{home_y + node_h}"
    assert path =~ "H #{child_x + node_w / 2}"
    assert path =~ "V #{child_y}"
  end

  test "stable wormhole lines are neutral and only known mass changes their width", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, big_child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, small_child} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, big, _} =
      Mapping.upsert_connection(map.mask_id, home.id, big_child.id, %{hole_type: "V753"})

    {:ok, small, _} =
      Mapping.upsert_connection(map.mask_id, home.id, small_child.id, %{hole_type: "Q003"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    big_path = view |> element("#connection-#{big.id}") |> render()
    small_path = view |> element("#connection-#{small.id}") |> render()

    assert big_path =~ "--class-ink: #9aa4b2"
    assert big_path =~ ~s(stroke-width="3")
    assert small_path =~ "--class-ink: #50d25a"
    assert small_path =~ ~s(stroke-width="1")
  end

  test "stable unidentified wormhole codes keep a neutral solid line", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, unnamed} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})

    {:ok, known_code, _} =
      Mapping.upsert_connection(map.mask_id, home.id, child.id, %{hole_type: "K162"})

    {:ok, unknown_code, _} =
      Mapping.upsert_connection(map.mask_id, home.id, unnamed.id, %{hole_type: "????"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    for link <- [known_code, unknown_code] do
      path = view |> element("#connection-#{link.id}") |> render()

      assert path =~ "--class-ink: #9aa4b2"
      refute path =~ "stroke-dasharray"
      refute path =~ "#ffb060"
      refute path =~ "#90ff90"
    end
  end

  test "mass and life states keep their line colors", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")

    states = [
      {%{mass_status: "destab"}, "#f5b544", nil},
      {%{mass_status: "critical"}, "#ff4747", nil},
      {%{time_status: "critical"}, "#ff4747", "4"},
      {%{time_status: "<1h"}, "#ff4747", "2 2"}
    ]

    links =
      for {{attrs, _color, _dash}, index} <- Enum.with_index(states, 2) do
        {:ok, child} =
          Mapping.add_system_to_map(map, %{solar_system_id: index, name: "J1503#{index}0"})

        {:ok, link, _} =
          Mapping.upsert_connection(
            map.mask_id,
            home.id,
            child.id,
            Map.put(attrs, :hole_type, "N770")
          )

        {link, attrs}
      end

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    for {{link, _attrs}, {_state_attrs, color, dash}} <- Enum.zip(links, states) do
      path = view |> element("#connection-#{link.id}") |> render()
      assert path =~ "--class-ink: #{color}"

      if dash do
        assert path =~ ~s(stroke-dasharray="#{dash}")
      else
        refute path =~ "stroke-dasharray"
      end
    end
  end

  test "stargate lines stay thin, gray and dashed", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, link, _} =
      Mapping.upsert_connection(map.mask_id, home.id, child.id, %{
        hole_type: "GATE",
        source: "gate",
        jumps: 2
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    path = view |> element("#connection-#{link.id}") |> render()

    assert path =~ "--class-ink: #6b7280"
    assert path =~ ~s(stroke-dasharray="2 4")
    assert path =~ ~s(stroke-width="1")
  end

  test "the chain legend documents every line and node cue", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    legend = view |> element("#show-chainLegend") |> render()

    for id <-
          ~w(stable frigate destab critical eol expiring gate favorite loop collapsed effect activity occupant selected statics class) do
      assert legend =~ ~s(id="legend-#{id}")
    end

    refute legend =~ "badge-error"
    refute legend =~ "badge-warning"
  end

  test "map-layout rearranges the tree", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{layout: "bottom"})

    node = view |> element("#node-#{system.id}") |> render()

    assert node =~ ", 590.0)"
    refute node =~ ", 60.0)"
    assert Settings.get(character).map_layout == "bottom"
  end

  test "the A button sits between the signature count and system badge", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    html = render(view)
    assert html =~ ~r|signatures.*toggle-automapper.*J150321|s
    refute html =~ "toggle-tracker"
    refute has_element?(view, "#signatures button .hero-map")

    toggle = view |> element("#toggle-automapper") |> render()

    assert toggle =~ ~r|>\s*A\s*<|
    assert toggle =~ "btn-primary"
    assert toggle =~ "Auto-mapper on for tracked characters"
  end

  test "the A button toggles auto-mapper for every tracked character", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_202, name: "Tracked Alt"})
    {:ok, untracked} = Accounts.upsert_character(%{eve_id: 43_203, name: "Idle Alt"})
    {:ok, _} = Accounts.update_character(untracked, %{tracked: false})

    conn =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id, untracked.eve_id]
      })

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#toggle-automapper") |> render_click()

    assert render(view) =~ "Auto-mapper off for 2 characters"
    refute Accounts.get_character(character.id).automapper
    refute Accounts.get_character(other.id).automapper
    assert Accounts.get_character(untracked.id).automapper

    view |> element("#toggle-automapper") |> render_click()

    assert render(view) =~ "Auto-mapper on for 2 characters"
    assert Accounts.get_character(character.id).automapper
    assert Accounts.get_character(other.id).automapper
  end

  test "the A button is disabled when no characters are tracked", %{
    conn: conn,
    character: character
  } do
    {:ok, _} = Accounts.update_character(character, %{tracked: false})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    toggle_html = view |> element("#toggle-automapper") |> render()

    assert toggle_html =~ "disabled"
    assert toggle_html =~ "Select a character to track before enabling auto-mapper"
  end

  defp node_html(map_html, system_id) do
    [_, rest] = String.split(map_html, ~s|<g id="node-#{system_id}"|, parts: 2)
    [node | _] = String.split(rest, ~s|<g id="node-|, parts: 2)
    node
  end
end
