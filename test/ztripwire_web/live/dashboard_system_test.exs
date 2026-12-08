defmodule ZtripwireWeb.Dashboard.SystemTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "system widget lists only the selected system and its connections", %{
    conn: conn,
    character: character
  } do
    {_mask, map, first} = setup_with_system(%{character: character}, "J150321")

    {:ok, second} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323", x: 600.0, y: 200.0})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, first.id, second.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert container =~ "J150321"
    assert container =~ "J150322"
    refute container =~ "J150323"
    refute container =~ ~s|title="Select system J150321"|

    view
    |> element("#system-container button[title='Select system J150322']")
    |> render_click()

    container = view |> element("#system-container") |> render()
    assert container =~ "J150321"
    assert container =~ "J150322"
    refute container =~ "J150323"
    refute container =~ ~s|title="Select system J150322"|
  end

  test "system widget lists gate neighbours of the selected k-space system", %{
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
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0},
      %{solar_system_id: 30_000_145, name: "Maurasi", security: 0.9},
      %{solar_system_id: 30_001_385, name: "Rancer", security: 0.3}
    ])

    seed_gates([{30_000_142, 30_000_144}, {30_000_142, 30_000_145}, {30_000_144, 30_000_145}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert container =~ "Perimeter"
    assert container =~ "Maurasi"
    refute container =~ "Rancer"

    view
    |> element("#system-container button[title='Select system Perimeter (1 jump from Jita)']")
    |> render_click()

    assert_patch(view, "/Perimeter")

    container = view |> element("#system-container") |> render()
    assert container =~ "Perimeter"
    assert container =~ "Maurasi"
    assert container =~ "Jita"
    assert container =~ "1 jump from Perimeter"
    refute container =~ ~s|title="Select system J150321"|
    assert view |> element("#topbar-system") |> render() =~ "Perimeter"
    assert render(view) =~ "Shortcuts"
  end

  test "system widget shows the closest blue loot buyer and selects it", %{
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
      %{solar_system_id: 30_000_138, name: "Ikuchi", security: 0.7},
      %{solar_system_id: 30_000_133, name: "Hirtamon", security: 0.6}
    ])

    seed_gates([{30_000_142, 30_000_138}, {30_000_138, 30_000_133}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert container =~ "Buyer: 2j"
    assert container =~ "Hirtamon"
    refute container =~ "Blue loot buyer"

    view
    |> element("#system-container button[title='Select blue loot buyer Hirtamon']")
    |> render_click()

    assert_patch(view, "/Hirtamon")
  end

  test "gate neighbours already on the map stay in the selector and select the map node", %{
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

    {:ok, _perimeter} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_144,
        name: "Perimeter",
        security: 1.0
      })

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert container =~ "Perimeter"
    assert container =~ "1 jump from Jita"

    view
    |> element("#system-container button[title='Select system Perimeter (1 jump from Jita)']")
    |> render_click()

    assert_patch(view, "/Perimeter")
    assert has_element?(view, "#system-favorite")
    assert view |> element("#system-container") |> render() =~ ~s|data-copy="Perimeter"|
    refute view |> element("#system-container") |> render() =~ ~s|title="Select system Perimeter"|
    assert view |> element("#topbar-system") |> render() =~ "Perimeter"
    assert length(Mapping.list_systems(map.mask_id)) == 3
  end

  test "a gate neighbour that is already a chain connection is listed once", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _hole} = setup_with_system(%{character: character}, "J150321")

    {:ok, jita} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_142,
        name: "Jita",
        security: 0.9
      })

    {:ok, perimeter} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 30_000_144,
        name: "Perimeter",
        security: 1.0
      })

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, jita.id, perimeter.id)

    seed_catalog([
      %{solar_system_id: 30_000_142, name: "Jita", security: 0.9},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 1.0}
    ])

    seed_gates([{30_000_142, 30_000_144}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert length(Regex.scan(~r/title="Select system Perimeter/, container)) == 1
    refute container =~ "1 jump from"
  end

  test "system widget lists no gate neighbours without gate data", %{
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

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    container = view |> element("#system-container") |> render()
    assert container =~ "Jita"
    refute container =~ "Perimeter"
    refute container =~ "1 jump from"
    refute container =~ "Blue loot buyer:"
  end

  test "system search selects a matching system", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html =
      view
      |> element(~s|nav form[phx-submit="system-search-submit"]|)
      |> render_submit(%{search: "j150321"})

    assert html =~ "J150321"
    assert render(view) =~ "J150321"
    assert view |> element("#system-search") |> render() =~ ~s|value=""|
    assert view |> element("#system-search") |> render() =~ ~s|placeholder="Search systems"|
  end

  test "selecting a search suggestion resets the search box", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|nav form[phx-submit="system-search-submit"]|)
    |> render_change(%{search: "j15"})

    view
    |> element(~s|nav button[title="Select J150321"]|)
    |> render_click()

    assert view |> element("#topbar-system") |> render() =~ "J150321"
    assert view |> element("#system-search") |> render() =~ ~s|value=""|
    assert view |> element("#system-search") |> render() =~ ~s|placeholder="Search systems"|
  end

  test "system search suggests systems outside the map", %{conn: conn, character: character} do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")
    seed_catalog([%{solar_system_id: 30_001_385, name: "Rancer", security: 0.3}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|nav form[phx-submit="system-search-submit"]|)
    |> render_change(%{search: "ranc"})

    suggestion = view |> element(~s|nav button[title="Select Rancer"]|) |> render()
    assert suggestion =~ "Rancer"
    assert suggestion =~ ~s|phx-click="system-search-pick"|

    view |> element(~s|nav button[title="Select Rancer"]|) |> render_click()

    assert_patch(view, "/Rancer")
    assert view |> element("#topbar-system") |> render() =~ "Rancer"
    assert view |> element("#system-container") |> render() =~ "Rancer"
    assert length(Mapping.list_systems(map.mask_id)) == 1
    assert view |> element("#system-search") |> render() =~ ~s|value=""|
  end

  test "submitting an outside k-space system name shows its statistics", %{
    conn: conn,
    character: character
  } do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")
    seed_catalog([%{solar_system_id: 30_001_385, name: "Rancer", security: 0.3}])

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|nav form[phx-submit="system-search-submit"]|)
    |> render_submit(%{search: "Rancer"})

    assert_patch(view, "/Rancer")
    assert view |> element("#topbar-system") |> render() =~ "Rancer"
    assert view |> element("#system-container") |> render() =~ "Rancer"
    assert length(Mapping.list_systems(map.mask_id)) == 1
  end

  test "selecting a system reflects it in the topbar and system widget", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|id="system-copy"|
    assert view |> element("#topbar-system") |> render() =~ "J150321"
    assert view |> element("#system-copy") |> render() =~ "J150321"

    view
    |> element("#system-container button[title='Select system J150322']")
    |> render_click()

    assert view |> element("#topbar-system") |> render() =~ "J150322"
    assert view |> element("#system-copy") |> render() =~ "J150322"

    copy_html = view |> element("#system-copy") |> render()
    assert copy_html =~ ~s|data-copy="J150322"|
    assert copy_html =~ "Copy J150322"
    refute copy_html =~ "disabled"

    for id <- ["#system-container", "#notes", "#signatures", "#chain-map", "#grid-stack"] do
      assert has_element?(view, id)
    end

    assert Mapping.get_system!(system.id).name == "J150321"
  end

  test "the notes add button slides the composer open and a submit closes it", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    assert has_element?(view, "#note-composer[data-open='false']")
    refute render(view) =~ "grid-rows-[1fr]"

    view |> element("#note-compose-toggle") |> render_click()

    assert has_element?(view, "#note-composer[data-open='true']")
    assert has_element?(view, "#note-compose-toggle[aria-expanded='true']")
    assert render(view) =~ "grid-rows-[1fr]"

    view
    |> element(~s|#note-composer form[phx-submit="comment-submit"]|)
    |> render_submit(%{comment: "slid in"})

    assert has_element?(view, "#note-composer[data-open='false']")
    assert has_element?(view, "#note-compose-toggle[aria-expanded='false']")

    html = render(view)
    assert html =~ "slid in"
    assert html =~ "1 notes"
  end

  test "adding a note leaves signatures untouched", %{conn: conn, character: character} do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, _sig} = Mapping.create_signature(system, %{sig_id: "ABC-123"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    view
    |> element(~s|#notes form[phx-submit="comment-submit"]|)
    |> render_submit(%{comment: "scouted"})

    html = render(view)
    assert html =~ "<textarea"
    assert html =~ "scouted"
    assert html =~ "1 notes"
    assert html =~ "ABC-123"
  end

  test "notes can be edited inline without leaving their system", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, comment} = Mapping.create_comment(system, %{body: "first draft"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    render_patch(view, "/J150321")

    refute has_element?(view, "#comment-#{comment.id} textarea")

    view |> element("#note-edit-#{comment.id}") |> render_click()

    assert view |> element("#comment-#{comment.id} textarea") |> render() =~ "first draft"

    view |> element("#note-edit-cancel-#{comment.id}") |> render_click()
    refute has_element?(view, "#comment-#{comment.id} textarea")
    assert render(view) =~ "first draft"

    view |> element("#note-edit-#{comment.id}") |> render_click()

    view
    |> element("#comment-#{comment.id} form[phx-submit='comment-edit-submit']")
    |> render_submit(%{comment: "second draft"})

    html = render(view)
    assert html =~ "second draft"
    refute html =~ "first draft"
    assert html =~ "1 notes"
    refute has_element?(view, "#comment-#{comment.id} textarea")

    assert %{body: "second draft", map_system_id: map_system_id} =
             Mapping.get_comment!(comment.id)

    assert map_system_id == system.id
  end

  test "wormhole statistics show the kill graph and keep the feed toggle", %{
    conn: conn,
    character: character
  } do
    {:ok, character} = Accounts.update_character(character, %{refresh_token: "refresh-token"})
    {mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    [map] = Mapping.list_maps_for_mask(mask.id)

    {:ok, hole} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_999,
        name: "J31000999",
        sys_class: "C3"
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/" <> hole.name)

    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#system-feed-toggle", "Feed")
    refute has_element?(view, "#system-set-destination")
    refute has_element?(view, ~s(button[phx-value-series="jumps"]))
    refute has_element?(view, ~s(button[phx-value-series="npc_kills"]))
    assert has_element?(view, ~s(button[phx-value-series="ship_kills"]))
    assert has_element?(view, ~s(button[phx-value-series="pod_kills"]))

    view |> element("#system-feed-toggle") |> render_click()

    assert render(view) =~ "Recent kills"
    refute has_element?(view, "#system-chart")
    assert has_element?(view, "#system-feed-toggle", "Graph")

    view |> element("#system-feed-toggle") |> render_click()

    assert has_element?(view, "#system-chart")
    refute render(view) =~ "Recent kills"
  end

  test "k-space statistics keep the full legend and the destination action", %{
    conn: conn,
    character: character
  } do
    {:ok, character} = Accounts.update_character(character, %{refresh_token: "refresh-token"})
    setup_with_system(%{character: character}, "Jita")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#system-set-destination")
    assert has_element?(view, ~s(button[phx-value-series="jumps"]))
    assert has_element?(view, ~s(button[phx-value-series="npc_kills"]))
  end

  test "the feed toggle swaps the graph for the kill stream", %{
    conn: conn,
    character: character
  } do
    setup_with_system(%{character: character}, "Jita")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#system-feed-toggle", "Feed")

    html = view |> element("#system-feed-toggle") |> render_click()

    assert html =~ "Recent kills"
    refute has_element?(view, "#system-chart")
    assert has_element?(view, "#system-feed-toggle", "Graph")
    assert Settings.get(character).chart_view == "feed"

    view |> element("#system-feed-toggle") |> render_click()

    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#system-feed-toggle", "Feed")
    refute render(view) =~ "Recent kills"
    assert Settings.get(character).chart_view == "graph"
  end

  test "notes can be pinned and sorted, and keep edit attribution", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, system} = setup_with_system(%{character: character}, "J150321")
    {:ok, first} = Mapping.create_comment(system, %{body: "first"}, character)
    {:ok, second} = Mapping.create_comment(system, %{body: "second"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")
    render_patch(view, "/J150321")

    view |> element("#note-sticky-#{second.id}") |> render_click()
    render(view)
    assert Mapping.get_comment!(second.id).sticky

    view |> element("#note-edit-#{first.id}") |> render_click()

    view
    |> element("#comment-#{first.id} form[phx-submit='comment-edit-submit']")
    |> render_submit(%{comment: "first edited"})

    updated = Mapping.get_comment!(first.id)
    assert updated.updated_by_id == character.id
    assert render(view) =~ "edited by"

    view |> element("#note-sort") |> render_click()
    assert render(view) =~ "second"
  end

  test "selecting a system outside the chain is ignored", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, foreign_mask} = Masks.create_mask(%{name: "Foreign", kind: "corporation"})
    {:ok, foreign_map} = Mapping.create_map(%{name: "Foreign", mask_id: foreign_mask.id})

    {:ok, foreign_system} =
      Mapping.add_system_to_map(foreign_map, %{solar_system_id: 31_000_777, name: "J199999"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = render_click(view, "select-system", %{"id" => foreign_system.id})

    refute html =~ "J199999"
  end

  test "opening a signature on a system outside the chain is ignored", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, foreign_mask} = Masks.create_mask(%{name: "Foreign", kind: "corporation"})
    {:ok, foreign_map} = Mapping.create_map(%{name: "Foreign", mask_id: foreign_mask.id})

    {:ok, foreign_system} =
      Mapping.add_system_to_map(foreign_map, %{solar_system_id: 31_000_778, name: "J199998"})

    {:ok, _signature} =
      Mapping.create_signature(
        foreign_system,
        %{sig_id: "FOR-001", site_type: "unknown"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    send(view.pid, {:open_node_signature, foreign_system.id, nil})
    html = render(view)

    refute html =~ "J199998"
    refute has_element?(view, "#sig-modal")
  end

  test "toggling a note outside the selected system is ignored", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, foreign_mask} = Masks.create_mask(%{name: "Foreign", kind: "corporation"})
    {:ok, foreign_map} = Mapping.create_map(%{name: "Foreign", mask_id: foreign_mask.id})

    {:ok, foreign_system} =
      Mapping.add_system_to_map(foreign_map, %{solar_system_id: 31_000_776, name: "J199997"})

    {:ok, comment} =
      Mapping.create_comment(foreign_system, %{body: "foreign note"}, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    send(view.pid, {:toggle_note_sticky, comment.id})
    render(view)

    refute Mapping.get_comment(comment.id).sticky
  end
end
