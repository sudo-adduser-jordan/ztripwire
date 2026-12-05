defmodule ZtripwireWeb.Dashboard.DemoMapTest do
  use ZtripwireWeb.DemoCase, async: true

  test "row guides label each level and span the chain edges", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)

    levels = guide_levels(view)

    assert length(levels) > 1
    assert levels == Enum.to_list(0..(length(levels) - 1))

    guides_html = view |> element("#map-row-guides") |> render()
    assert guides_html =~ "border-dashed"
    assert guides_html =~ ~r/data-guide-y="[-\d.]+"/
    assert length(Regex.scan(~r/data-guide-y=/, guides_html)) == length(levels)

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{layout: "right"})

    levels = guide_levels(view)
    home_row = Enum.find_index(levels, &(&1 == 0))

    assert Enum.count(levels, &(&1 == 0)) == 1
    assert home_row > 0
    assert levels == Enum.map(0..(length(levels) - 1), &abs(&1 - home_row))
  end

  test "the demo map shows the tracked character badge and its tooltip", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    map_html = view |> element("#map") |> render()

    assert map_html =~ "<foreignobject"
    assert map_html =~ ~s(width="28")
    assert map_html =~ "https://images.evetech.net/characters/9000002/portrait?size=64"
    assert map_html =~ "https://images.evetech.net/types/85086/render?size=64"
    refute map_html =~ "<title>Demo User"
    assert has_element?(view, "#occupant-tips foreignobject", "Demo User - Cenotaph")
  end

  test "the demo map stacks corp mates at home and the trade hubs", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    assert has_element?(view, "#occupant-tips foreignobject", "Demo User - Cenotaph")
    assert has_element?(view, "#occupant-tips foreignobject", "Vexa Dural - Loki")
    assert has_element?(view, "#occupant-tips foreignobject", "Korrin Vale - Tengu")
    assert has_element?(view, "#occupant-tips foreignobject", "Nyx Ardent - Astero")
    assert has_element?(view, "#occupant-tips foreignobject", "Sable Fenn - Stratios")
    assert has_element?(view, "#occupant-tips foreignobject", "Orm Kestrel - Buzzard")
    assert has_element?(view, "#occupant-tips foreignobject", "Rhea Talvan - Legion")
    assert has_element?(view, "#occupant-tips foreignobject", "Jax Corvane - Proteus")
    assert has_element?(view, "#occupant-tips foreignobject", "Ilya Stroud - Manticore")
    assert has_element?(view, "#occupant-tips foreignobject", "Pell Mercer - Sabre")
    assert has_element?(view, "#occupant-tips foreignobject", "Wren Sato - Porpoise")
  end

  test "the demo map hints the closing loop edge without drawing it", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    connections = Demo.list_connections_with_endpoints(state, map.mask_id)
    cycle = Mapping.cycle_connection_ids(connections)

    {closing, from, to} =
      Enum.find(connections, fn {conn, _from, _to} -> MapSet.member?(cycle, conn.id) end)

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    refute has_element?(view, "#connection-#{closing.id}")
    assert has_element?(view, "#node-#{from.id} rect[stroke-dasharray='6 4']")
    assert has_element?(view, "#node-#{to.id} rect[stroke-dasharray='6 4']")
  end

  test "collapsing a loop system rolls up its branch on both views", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    connections = Demo.list_connections_with_endpoints(state, map.mask_id)
    {closing, _, _} = Enum.find(connections, fn {conn, _, _} -> conn.hole_type == "B520" end)
    c6 = Enum.find(systems, &(&1.name == "J150325"))
    child = Enum.find(systems, &(&1.name == "J150326"))
    loop_peer = Enum.find(systems, &(&1.name == "Amarr"))

    trade = Enum.find(state.maps, &(&1.name == "Trade Hub"))
    trade_systems = Demo.list_chain_systems(state, trade, false)
    trade_connections = Demo.list_connections_with_endpoints(state, trade.mask_id)

    {trade_closing, _, _} =
      Enum.find(trade_connections, fn {conn, _, _} -> conn.hole_type == "B520" end)

    parent = Enum.find(trade_systems, &(&1.name == "J150330"))
    peer = Enum.find(trade_systems, &(&1.name == "Amarr"))
    rens = Enum.find(trade_systems, &(&1.name == "Rens"))

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> render_click("toggle-collapse", %{id: c6.id})

    assert has_element?(view, "#node-#{c6.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{child.id}")
    assert has_element?(view, "#node-#{loop_peer.id}")
    refute has_element?(view, "#connection-#{closing.id}")

    render_click(view, "switch-map", %{"id" => "6"})
    render_click(view, "toggle-collapse", %{id: parent.id})

    assert has_element?(view, "#node-#{parent.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{peer.id}")
    refute has_element?(view, "#connection-#{trade_closing.id}")

    render_click(view, "expand-all", %{})
    render_click(view, "toggle-collapse", %{id: peer.id})

    assert has_element?(view, "#node-#{peer.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{rens.id}")
    assert has_element?(view, "#node-#{parent.id}")
    refute has_element?(view, "#connection-#{trade_closing.id}")
  end

  test "double-clicking a node collapses its branch until it is expanded", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    home_id = Mapping.chain_home_id(systems, map)
    hidden = Enum.find(systems, &(&1.id != home_id))
    total = length(systems)

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    assert has_element?(view, "#node-#{home_id}[data-collapsed='false']")

    view |> render_click("toggle-collapse", %{id: home_id})

    refute has_element?(view, "#node-#{hidden.id}")
    assert has_element?(view, "#node-#{home_id}[data-collapsed='true']")
    assert has_element?(view, "#expand-all")
    assert render(view) =~ "1 / #{total} systems"

    assert has_element?(
             view,
             "#node-#{home_id} title",
             "#{total - 1} systems hidden - double-click to expand"
           )

    view |> element("#expand-all") |> render_click()

    assert has_element?(view, "#node-#{hidden.id}")
    refute has_element?(view, "#expand-all")
    assert render(view) =~ "#{total} systems"

    view |> element("#toggle-lock") |> render_click()
    view |> render_click("toggle-collapse", %{id: home_id})

    assert has_element?(view, "#node-#{home_id}[data-collapsed='true']")
  end

  test "selecting a hidden system expands the chain", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    home_id = Mapping.chain_home_id(systems, map)
    hidden = Enum.find(systems, &(&1.id != home_id))

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> render_click("toggle-collapse", %{id: home_id})
    assert has_element?(view, "#node-#{home_id}[data-collapsed='true']")

    view |> render_click("system-search-submit", %{search: hidden.name})

    assert has_element?(view, "#node-#{hidden.id}")
    refute has_element?(view, "#node-#{home_id}[data-collapsed='true']")
  end

  test "a collapse is remembered per map while the dashboard session lasts", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    home_id = Mapping.chain_home_id(systems, map)

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> render_click("toggle-collapse", %{id: home_id})
    view |> element("#newTab") |> render_click()

    view
    |> element("#chainTabs button[phx-click='switch-map'][phx-value-id='#{map.id}']")
    |> render_click()

    assert has_element?(view, "#node-#{home_id}[data-collapsed='true']")
  end

  test "demo wormhole signatures are labelled with their connection destination", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")

    assert html =~ "J150322"
    assert html =~ "J150327"
    assert html =~ "J150329"
    refute html =~ "Unstable Wormhole (O477)"
    refute html =~ "Unstable Wormhole (Y683)"
    refute html =~ "Unstable Wormhole (N062)"
  end

  test "the demo map renders every seeded node with show all off", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    map_html = view |> element("#chain-map") |> render()

    assert length(Regex.scan(~r/id="node-/, map_html)) == 27
  end

  test "demo user is tracked at home in a Cenotaph", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Demo User"
    refute view |> element("nav") |> render() =~ "Cenotaph"
    refute has_element?(view, "div[title='Characters tracked on chain']")

    map_html = view |> element("#map") |> render()
    assert map_html =~ "characters/9000002/portrait"
    assert has_element?(view, "#occupant-tips foreignobject", "Demo User - Cenotaph")
  end

  test "untracking the demo user clears their occupancy badge", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")
    assert view |> element("#map") |> render() =~ "Demo User"

    view
    |> element("button[phx-click='toggle-character-tracked'][phx-value-id='1']")
    |> render_click()

    refute view |> element("#map") |> render() =~ "Demo User"
  end

  test "demo mode provisions its own editable mask", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")
    assert html =~ "Demo mode"

    assert html =~ "C3"
    assert html =~ "Lost Hub"

    view
    |> element("#chain-zoom-reset")
    |> render_click()

    assert_push_event(view, "reset-pan", %{x: x, y: y})
    assert is_number(x)
    assert is_number(y)
    assert render(view) =~ "1953.125 1367.1875"

    map_html = view |> element("#chain-map") |> render()
    assert map_html =~ "Home"
  end

  test "switching demo masks and map tabs recenters the map", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    render_click(view, "switch-mask", %{"id" => "3"})
    assert_push_event(view, "reset-pan", %{x: _, y: _, zoom: _})

    render_click(view, "switch-mask", %{"id" => "2"})
    assert_push_event(view, "reset-pan", %{x: _, y: _, zoom: _})

    render_click(view, "switch-mask", %{"id" => "4"})
    assert_push_event(view, "reset-pan", %{x: _, y: _, zoom: _})

    render_click(view, "switch-map", %{"id" => "6"})
    assert_push_event(view, "reset-pan", %{x: _, y: _, zoom: _})

    state = Demo.fixture()
    trade_hub = Enum.find(state.maps, &(&1.name == "Trade Hub"))
    systems = Demo.list_chain_systems(state, trade_hub, true)
    {x, y} = Mapping.home_center(systems, trade_hub)

    html = view |> element("#chain-map") |> render()
    assert html =~ "viewBox=\"#{x} #{y} "
    assert has_element?(view, "#chain-map[data-map-id='6']")
  end

  test "demo masks and map tabs render the shared tree layout", %{conn: conn} do
    state = Demo.fixture()
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    checks = [{"3", 7, "Thera"}, {"4", 5, "J150321"}, {"4", 6, "Jita"}, {"2", 8, "J150500"}]

    Enum.each(checks, fn {mask_id, map_id, home_name} ->
      render_click(view, "switch-mask", %{"id" => mask_id})

      if map_id == 6 do
        render_click(view, "switch-map", %{"id" => "6"})
      end

      map = Enum.find(state.maps, &(&1.id == map_id))
      systems = Demo.list_chain_systems(state, map, false)
      home = Enum.find(systems, &(&1.name == home_name))
      leaf = Enum.find(systems, &(&1.id != home.id))

      assert has_element?(
               view,
               ~s|#node-#{home.id}[transform="translate(#{home.x}, #{home.y})"]|
             )

      assert has_element?(
               view,
               ~s|#node-#{leaf.id}[transform="translate(#{leaf.x}, #{leaf.y})"]|
             )
    end)
  end
end
