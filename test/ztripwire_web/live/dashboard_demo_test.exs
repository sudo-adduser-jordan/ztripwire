defmodule ZtripwireWeb.Dashboard.DemoTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "demo mode explains missing SSO configuration", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Demo mode"
    assert html =~ "EVESSO_CLIENT_ID"
    refute html =~ "/auth/evesso"
  end

  test "demo mode shows the official SSO button when credentials exist", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      {:ok, _view, html} = live(conn, ~p"/dashboard")

      assert html =~ "Demo mode"
      assert html =~ "/auth/evesso"
      refute html =~ "EVESSO_CLIENT_ID"
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "demo mode mounts without a session and opens settings in the grid", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Demo mode"
    assert html =~ "Demo User"
    assert has_element?(view, "#grid-stack")
    assert has_element?(view, "#grid-stack[phx-hook='GridStack']")
    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#chain-map")

    assert has_element?(view, "#settings-shortcut[phx-hook='SettingsShortcut']")
    refute has_element?(view, "#settings-widget")

    open_settings(view)
    assert has_element?(view, "#grid-stack #settings-widget")
    refute has_element?(view, "#settings-widget[phx-window-keydown]")
    assert render(view) =~ "Theme"
    assert render(view) =~ "←"

    view
    |> render_keydown("toggle-settings", %{"key" => "Escape"})

    refute has_element?(view, "#settings-widget")
    assert render(view) =~ "→"

    view
    |> render_keydown("toggle-settings", %{"key" => "Escape"})

    assert has_element?(view, "#settings-widget")
    assert render(view) =~ "←"
  end

  test "row guides label each level and span the chain edges", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)

    levels = guide_levels(view)

    assert length(levels) > 1
    assert levels == Enum.to_list(0..(length(levels) - 1))

    guides_html = view |> element("#map-row-guides") |> render()
    assert guides_html =~ ~s(preserveAspectRatio="none")
    assert guides_html =~ ~s(x1="1%")
    assert guides_html =~ ~s(x2="99%")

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
    |> element("button[phx-click='switch-map'][phx-value-id='#{map.id}']")
    |> render_click()

    assert has_element?(view, "#node-#{home_id}[data-collapsed='true']")
  end

  test "widgets settings tab hides unchecked widgets and keeps the settings panel", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "widgets"})

    assert has_element?(view, "#toggle-widget-system")
    assert has_element?(view, "#toggle-widget-notes")
    assert has_element?(view, "#toggle-widget-signatures")
    assert has_element?(view, "#toggle-widget-map")
    refute has_element?(view, "#toggle-widget-settings")

    view |> element("#toggle-widget-notes") |> render_click()
    refute has_element?(view, "#notes")
    assert has_element?(view, "#system-container")
    assert has_element?(view, "#settings-widget")

    view |> element("#toggle-widget-notes") |> render_click()
    assert has_element?(view, "#notes")

    view |> element("#toggle-widget-map") |> render_click()
    refute has_element?(view, "#chain-map")
    refute has_element?(view, "#map")

    view |> element("#toggle-widget-system") |> render_click()
    refute has_element?(view, "#system-container")

    view |> element("#toggle-widget-signatures") |> render_click()
    refute has_element?(view, "#signatures")
  end

  test "theme settings list phoenix, carbon and eve-online in core and drop the mapper themes", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    for mode <- ~w(system light dark) do
      refute has_element?(view, "button[data-phx-mode='#{mode}']")
    end

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})

    core = view |> element("#theme-container-core") |> render()
    pirate = view |> element("#theme-container-pirate") |> render()

    for theme <- ~w(phoenix carbon eve-online) do
      assert core =~ ~s|id="theme-button-#{theme}"|
    end

    assert length(Regex.scan(~r/data-theme-swatch/, core)) == 4 * 3

    assert has_element?(view, "#toggle-dark-mode")
    assert has_element?(view, "#toggle-solid-background")
    assert has_element?(view, "#font-select")
    assert has_element?(view, "#toggle-background-image")
    assert has_element?(view, "#background-image-form")
    assert has_element?(view, "#toggle-background-video")
    refute has_element?(view, "#background-video-form")
    refute has_element?(view, "#theme-container-mapper")

    for theme <- ~w(light dark native native-dark eve ztripwire wanderer) do
      refute core =~ ~s|id="theme-button-#{theme}"|
      refute pirate =~ ~s|id="theme-button-#{theme}"|
    end
  end

  test "demo background media is kept in memory", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})

    view
    |> element("#background-image-form")
    |> render_change(%{background: "https://cdn.test/demo-bg.jpg"})

    assert view |> element("#page-background img") |> render() =~ "https://cdn.test/demo-bg.jpg"
    assert has_element?(view, "#page-background[data-custom-image='true']")
    assert has_element?(view, "#page-background[data-video='false']")

    view |> element("#toggle-background-image") |> render_click()

    refute has_element?(view, "#page-background img")
    assert has_element?(view, "#page-background[data-image='false']")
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

  test "the star stacks the seeded favorite hubs under every k-space system", %{conn: conn} do
    seed_catalog([
      %{solar_system_id: 30_002_659, name: "Dodixie", security: 0.9},
      %{solar_system_id: 30_002_053, name: "Hek", security: 0.8},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 0.9},
      %{solar_system_id: 30_001_363, name: "Sobaseki", security: 0.8}
    ])

    seed_gates([
      {30_002_659, 30_002_053},
      {30_002_659, 30_000_144},
      {30_000_144, 30_001_363},
      {30_000_142, 30_002_053}
    ])

    {:ok, view, html} = live(conn, ~p"/dashboard")

    refute html =~ ~s(data-favorite="true")
    assert has_element?(view, "#show-favorite[aria-pressed='false']")

    view |> element("#show-favorite") |> render_click()

    assert has_element?(view, "#show-favorite[aria-pressed='true']")
    refute render(view) =~ "No gate route"

    assert_push_event(view, "center-home", %{id: id})
    assert is_integer(id)
    refute_push_event(view, "reset-pan", %{})

    leaves = view |> element("#map-favorite-nodes") |> render()

    assert leaves =~ "Hek"
    assert leaves =~ "Perimeter"
    assert leaves =~ "Sobaseki"
    assert leaves =~ ~r/>1 from Dodixie</
    assert leaves =~ ~r/>2 from Dodixie</
    assert leaves =~ ~r/>1 from Jita</
    assert length(Regex.scan(~r/id="favorite-node-/, leaves)) == 6
    assert render(view) =~ ~s(id="favorite-edge--1")

    view |> element("#show-favorite") |> render_click()

    refute render(view) =~ ~s(data-favorite="true")
  end

  test "the star relayouts the chain onto the favorite grid", %{conn: conn} do
    seed_catalog([
      %{solar_system_id: 30_002_659, name: "Dodixie", security: 0.9},
      %{solar_system_id: 30_002_053, name: "Hek", security: 0.8},
      %{solar_system_id: 30_000_144, name: "Perimeter", security: 0.9},
      %{solar_system_id: 30_001_363, name: "Sobaseki", security: 0.8}
    ])

    seed_gates([
      {30_002_659, 30_002_053},
      {30_002_659, 30_000_144},
      {30_000_144, 30_001_363},
      {30_000_142, 30_002_053}
    ])

    {:ok, view, _html} = live(conn, ~p"/dashboard")
    before = node_positions(view)

    view |> element("#show-favorite") |> render_click()
    after_toggle = node_positions(view)

    assert map_size(after_toggle) > map_size(before)
    assert Enum.any?(before, fn {id, position} -> Map.get(after_toggle, id) != position end)
    assert after_toggle |> Map.values() |> Enum.uniq() |> length() == map_size(after_toggle)

    {node_w, _node_h} = Mapping.node_size()

    after_toggle
    |> Enum.group_by(fn {_id, {_x, y}} -> y end)
    |> Enum.each(fn {_y, row} ->
      xs = row |> Enum.map(fn {_id, {x, _y}} -> x end) |> Enum.sort()

      for [left, right] <- Enum.chunk_every(xs, 2, 1, :discard) do
        assert right - left >= node_w
      end
    end)
  end

  defp node_positions(view) do
    view
    |> element("#chain-map")
    |> render()
    |> then(
      &Regex.scan(
        ~r/id="(node-\d+|favorite-node--?\d+)"[^>]*transform="translate\(([-\d.]+), ([-\d.]+)\)"/,
        &1,
        capture: :all_but_first
      )
    )
    |> Map.new(fn [id, x, y] -> {id, {String.to_float(x), String.to_float(y)}} end)
  end

  test "the star explains a missing SDE gate table", %{conn: conn} do
    Gates.clear()

    {:ok, view, _html} = live(conn, ~p"/dashboard")
    view |> element("#show-favorite") |> render_click()

    assert render(view) =~ "Gate routes need the SDE gate data"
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
    assert html =~ "ABC-123"

    view
    |> element("#chain-zoom-reset")
    |> render_click()

    assert_push_event(view, "reset-pan", %{x: x, y: y})
    assert is_number(x)
    assert is_number(y)
    assert render(view) =~ "1250.0 875.0"

    map_html = view |> element("#chain-map") |> render()
    assert map_html =~ "Home"
  end

  test "top bar renders ESI fallbacks and grid lock toggles", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "24317"
    refute html =~ "Down"
    assert html =~ ~s|id="topbar"|
    assert html =~ "fixed"
    assert html =~ ~s|id="lock-button"|
    assert html =~ ~s|data-grid-locked="true"|

    view |> element("#lock-button") |> render_click()
    assert render(view) =~ ~s|data-grid-locked="false"|

    view |> element("#lock-button") |> render_click()
    assert render(view) =~ ~s|data-grid-locked="true"|
  end

  test "typing in system search sends nothing until submit", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")

    refute html =~ ~s|phx-change="system-search"|
    assert html =~ ~s|phx-submit="system-search-submit"|
  end

  test "deleting the last demo map reseeds it", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    assert render(view) =~ "Deleted Demo"
    assert has_element?(view, "#chainTabs button[title='Trade Hub']")

    view |> element("#map-edit") |> render_click()
    view |> element("#map-modal #delete-map") |> render_click()

    assert render(view) =~ "Deleted Trade Hub"
    assert has_element?(view, "#chainTabs button[title='Demo']")

    map_html = view |> element("#chain-map") |> render()

    assert length(Regex.scan(~r/id="node-/, map_html)) > 1
  end

  test "demo user is admin and sees the Admin settings tab", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)

    assert render(view) =~ "Admin"
    assert render(view) =~ "Mask administration"
  end

  test "demo admin manages mask members in memory", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "admin"})

    assert has_element?(view, "#admin-mask-3")
    assert has_element?(view, "#admin-mask-4")
    assert has_element?(view, "#branding-form")

    html =
      view
      |> element(~s|#admin-mask-4 form[phx-submit="add-mask-member"]|)
      |> render_submit(%{"mask_id" => "4", "eve_id" => "555002", "name" => "Sneaky"})

    assert html =~ "Added Sneaky to Demo Corporation"
    assert html =~ "Sneaky"
    assert Accounts.get_character_by_eve_id(555_002) == nil

    html =
      render_click(view, "remove-mask-member", %{
        "mask_id" => "4",
        "character_id" => "555002"
      })

    assert html =~ "Removed Sneaky from Demo Corporation"
    refute html =~ "Sneaky (555002)"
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

  test "demo mode creates and switches masks in memory", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})
    view |> element("button[phx-click='toggle-new-mask']") |> render_click()

    html =
      view
      |> element("#new-mask-form")
      |> render_submit(%{"name" => "Staging", "corporation_id" => ""})

    assert html =~ "Created Staging"
    assert has_element?(view, "#mask-cards")
    assert render(view) =~ "Staging"
    refute Enum.any?(Masks.list_masks(), &(&1.name == "Staging"))

    assert view |> element("#topbar-mask") |> render() =~ "Demo Corporation"

    render_click(view, "switch-mask", %{"id" => "3"})

    assert view |> element("#topbar-mask") |> render() =~ "Public"
    assert render(view) =~ "Thera"

    render_click(view, "switch-mask", %{"id" => "2"})

    assert view |> element("#topbar-mask") |> render() =~ "Private"
    assert render(view) =~ "J150500"
  end

  test "demo dropdowns dot the tracked user and mask green", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='1'] .avatar-online"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='2'] .avatar-offline"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='3'] .avatar-offline"
           )
  end

  test "demo add character buttons explain SSO is unavailable", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Add character"
    refute html =~ "/auth/evesso"

    html =
      view
      |> element("button[phx-click='add-character']")
      |> render_click()

    assert html =~ "EVE SSO is not configured"

    open_settings(view)
    settings_html = view |> element("#settings-widget") |> render()
    assert settings_html =~ "add-character"
  end

  test "account tab manages characters and masks", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      {:ok, view, _html} = live(conn, ~p"/dashboard")

      open_settings(view)
      html = render_click(view, "settings-tab", %{"tab" => "account"})

      assert html =~ "Add character"
      assert html =~ "remove-character"
      assert html =~ "toggle-new-mask"
      assert html =~ "delete-mask"
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end
end
