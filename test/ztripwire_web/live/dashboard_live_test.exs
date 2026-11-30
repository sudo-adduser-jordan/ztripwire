defmodule ZtripwireWeb.DashboardLiveTest do
  use ZtripwireWeb.ConnCase, async: false

  alias Ztripwire.Accounts
  alias Ztripwire.Demo
  alias Ztripwire.Layouts
  alias Ztripwire.Mapping
  alias Ztripwire.Masks
  alias Ztripwire.Repo
  alias Ztripwire.Settings
  alias Ztripwire.Systems
  alias Ztripwire.Systems.Gates

  setup do
    Ztripwire.Tracking.Presence.clear()
    {:ok, character} = Accounts.upsert_character(%{eve_id: 42_000, name: "Kariyo Astrien"})
    on_exit(fn -> stop_trackers() end)
    %{character: character}
  end

  defp stop_trackers do
    Ztripwire.TrackingRegistry
    |> Registry.select([{{:"$1", :"$2", :_}, [], [:"$2"]}])
    |> Enum.each(&DynamicSupervisor.terminate_child(Ztripwire.Tracking.PollerSupervisor, &1))
  end

  defp login(conn, character) do
    Plug.Test.init_test_session(conn, %{
      "current_user" => %{"id" => character.eve_id, "name" => character.name}
    })
  end

  defp login_legacy(conn, character) do
    Plug.Test.init_test_session(conn, %{
      current_user: %{id: character.eve_id, name: character.name}
    })
  end

  defp enable_pollers do
    previous = Application.get_env(:ztripwire, :pollers_enabled)
    Application.put_env(:ztripwire, :pollers_enabled, true)

    on_exit(fn ->
      Application.put_env(:ztripwire, :pollers_enabled, previous)
      Ztripwire.Tracking.stop_all_pollers()
    end)
  end

  test "anonymous visitors get the demo dashboard", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")
    assert html =~ "Demo mode"
    assert html =~ "Demo User"
  end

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
    assert has_element?(view, "#grid-stack")
    assert has_element?(view, "#grid-stack[phx-hook='GridStack']")
    assert has_element?(view, "#system-chart")
    assert has_element?(view, "#chain-map")

    assert has_element?(view, "#settings-shortcut[phx-hook='SettingsShortcut']")
    refute has_element?(view, "#settings-widget")

    view |> element("#settings-button") |> render_click()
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

  test "non-admins cannot open the admin settings tab", %{conn: conn, character: character} do
    {:ok, view, _html} = conn |> login(character) |> live(~p"/dashboard")

    refute Accounts.admin?(character)

    html = render_click(view, "open-settings", %{"tab" => "admin"})

    assert has_element?(view, "#settings-widget")
    refute html =~ "Add corporation"
    refute html =~ ">Branding<"

    html = render_click(view, "settings-tab", %{"tab" => "admin"})

    refute html =~ "Add corporation"
    assert html =~ "Admin access required"
  end

  test "a rejected map background is not applied", %{conn: conn, character: character} do
    {:ok, view, _html} = conn |> login(character) |> live(~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    view |> render_click("settings-tab", %{"tab" => "map"})

    form = element(view, ~s|#settings-widget form[phx-change="map-background"]|)

    html = render_change(form, %{background: "https://cdn.test/bg.png"})
    assert html =~ "background-image: url("
    assert html =~ "cdn.test/bg.png"

    html = render_change(form, %{background: "https://cdn.test/x');color:red"})

    assert html =~ "cdn.test/bg.png"
    refute html =~ "cdn.test/x"
  end

  test "row guides label rows by depth and span the chain edges", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    map_html = view |> element("#map") |> render()

    levels =
      ~r/data-guide-y="[-\d.]+"[^>]*>\s*(\d+)\s*<\/span>/
      |> Regex.scan(map_html, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(&String.to_integer/1)

    assert length(levels) > 1
    assert levels == Enum.to_list(0..(length(levels) - 1))

    guides_html = view |> element("#map-row-guides") |> render()
    assert guides_html =~ ~s(preserveAspectRatio="none")
    assert guides_html =~ ~s(x1="1%")
    assert guides_html =~ ~s(x2="99%")
  end

  test "row levels count outward from the home row", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{layout: "right"})

    levels =
      view
      |> element("#map")
      |> render()
      |> then(fn html ->
        ~r/data-guide-y="[-\d.]+"[^>]*>\s*(\d+)\s*<\/span>/
        |> Regex.scan(html, capture: :all_but_first)
        |> List.flatten()
        |> Enum.map(&String.to_integer/1)
      end)

    home_row = Enum.find_index(levels, &(&1 == 0))

    assert home_row
    assert home_row > 0
    assert Enum.count(levels, &(&1 == 0)) == 1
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

  test "collapsing a loop system rolls up its branch", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    connections = Demo.list_connections_with_endpoints(state, map.mask_id)
    {closing, _, _} = Enum.find(connections, fn {conn, _, _} -> conn.hole_type == "B520" end)
    c6 = Enum.find(systems, &(&1.name == "J150325"))
    child = Enum.find(systems, &(&1.name == "J150326"))
    loop_peer = Enum.find(systems, &(&1.name == "Amarr"))

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> render_click("toggle-collapse", %{id: c6.id})

    assert has_element?(view, "#node-#{c6.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{child.id}")
    assert has_element?(view, "#node-#{loop_peer.id}")
    refute has_element?(view, "#connection-#{closing.id}")
  end

  test "collapsing a loop branch hides the loop peer on the Trade Hub view", %{conn: conn} do
    state = Demo.fixture()
    trade = Enum.find(state.maps, &(&1.name == "Trade Hub"))
    systems = Demo.list_chain_systems(state, trade, false)
    connections = Demo.list_connections_with_endpoints(state, trade.mask_id)
    {closing, _, _} = Enum.find(connections, fn {conn, _, _} -> conn.hole_type == "B520" end)
    parent = Enum.find(systems, &(&1.name == "J150330"))
    peer = Enum.find(systems, &(&1.name == "Amarr"))

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    render_click(view, "switch-map", %{"id" => "6"})
    render_click(view, "toggle-collapse", %{id: parent.id})

    assert has_element?(view, "#node-#{parent.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{peer.id}")
    refute has_element?(view, "#connection-#{closing.id}")

    render_click(view, "expand-all", %{})
    render_click(view, "toggle-collapse", %{id: peer.id})

    rens = Enum.find(systems, &(&1.name == "Rens"))
    assert has_element?(view, "#node-#{peer.id}[data-collapsed='true']")
    refute has_element?(view, "#node-#{rens.id}")
    assert has_element?(view, "#node-#{parent.id}")
    refute has_element?(view, "#connection-#{closing.id}")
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
  end

  test "collapsing works on a locked map", %{conn: conn} do
    state = Demo.fixture()
    map = hd(state.maps)
    systems = Demo.list_chain_systems(state, map, false)
    home_id = Mapping.chain_home_id(systems, map)

    {:ok, view, _html} = live(conn, ~p"/dashboard")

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

  test "personal chains only show the session characters as occupants", %{
    conn: conn,
    character: character
  } do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_000_201,
        corporation_name: "Home Corp"
      })

    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, mate} =
      Accounts.upsert_character(%{
        eve_id: 42_610,
        name: "Corp Mate",
        corporation_id: 98_000_201,
        corporation_name: "Home Corp"
      })

    {:ok, foreign} =
      Accounts.upsert_character(%{
        eve_id: 42_620,
        name: "Foreign Pilot",
        corporation_id: 98_000_202,
        corporation_name: "Foreign Corp"
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(character, map, system)
    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(mate, map, system)
    {:ok, _} = Ztripwire.Tracking.TestPresence.ensure_started(foreign, map, system)

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    assert map_html =~ "Kariyo Astrien"
    refute map_html =~ "Corp Mate"
    refute map_html =~ "Foreign Pilot"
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

  test "the tooltip prefers the ship type name and hides raw ship names", %{
    conn: conn,
    character: character
  } do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: "u'ⁿ'",
        ship_type_id: 587
      )

    send(
      view.pid,
      {:topbar_loaded,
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

  test "the tooltip widens to fit a long ship name", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: "A Very Long Ship Name",
        ship_type_id: 587
      )

    render_click(view, "refresh-occupants", %{})

    map_html = view |> element("#map") |> render()
    [_, width] = Regex.run(~r/<foreignobject[^>]*width="([\d.]+)"/, map_html)
    {width, _rest} = Float.parse(width)

    assert width > 280.0
  end

  test "the tooltip hides a slash ship name", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: "/",
        ship_type_id: 587
      )

    render_click(view, "refresh-occupants", %{})

    html = view |> element("#map") |> render()

    assert html =~ "Kariyo Astrien"
    refute html =~ "Kariyo Astrien - /"
  end

  test "every session character with a token gets a tracker but only tracked ones get a viewer",
       %{
         conn: conn,
         character: character
       } do
    enable_pollers()

    {:ok, character} =
      Accounts.upsert_character(%{eve_id: character.eve_id, refresh_token: "one"})

    {:ok, other} =
      Accounts.upsert_character(%{eve_id: 42_600, name: "Alt Pilot", refresh_token: "two"})

    {:ok, other} = Accounts.update_character(other, %{tracked: false})

    conn =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, _view, _html} = live(conn, ~p"/dashboard")

    assert Ztripwire.Tracking.tracking?(character)
    assert Ztripwire.Tracking.tracking?(other)
    assert Ztripwire.Tracking.Presence.viewers(character.eve_id) > 0
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) == 0
  end

  test "account card outlines toggle tracking and swap the active viewer", %{
    conn: conn,
    character: character
  } do
    enable_pollers()

    {:ok, character} =
      Accounts.upsert_character(%{eve_id: character.eve_id, refresh_token: "one"})

    {:ok, other} =
      Accounts.upsert_character(%{eve_id: 42_601, name: "Alt Pilot", refresh_token: "two"})

    conn =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert has_element?(view, "#character-card-#{character.id}[aria-pressed='true']")
    assert has_element?(view, "#character-card-#{other.id}[aria-pressed='false']")
    assert has_element?(view, "#character-card-#{character.id}.border-success")
    refute has_element?(view, "#character-card-#{other.id}.border-success")
    assert Ztripwire.Tracking.Presence.viewers(character.eve_id) > 0
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) == 0

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    assert Accounts.get_character(other.id).tracked
    refute Accounts.get_character(character.id).tracked
    assert Ztripwire.Tracking.tracking?(other)
    assert Ztripwire.Tracking.tracking?(character)
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) > 0
    assert Ztripwire.Tracking.Presence.viewers(character.eve_id) == 0
    assert has_element?(view, "#character-card-#{other.id}.border-success")
    refute has_element?(view, "#character-card-#{character.id}.border-success")

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    refute Accounts.get_character(other.id).tracked
    assert Ztripwire.Tracking.tracking?(other)
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) == 0
    refute has_element?(view, "#character-card-#{other.id}.border-success")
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
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    [map] = Repo.all(Mapping.Map)
    [system] = Mapping.list_systems(map.mask_id)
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

  test "logged in characters get their own map instead of the demo map", %{
    conn: conn,
    character: character
  } do
    {:ok, _view, html} = live(login(conn, character), ~p"/dashboard")

    refute html =~ "Demo mode"
    refute html =~ "Demo User"
    refute html =~ "J150321"
    assert html =~ character.name
    assert html =~ "Jita"
  end

  test "legacy sessions with nested atom keys still provision the character", %{
    conn: conn,
    character: character
  } do
    {:ok, _view, html} = live(login_legacy(conn, character), ~p"/dashboard")

    refute html =~ "Demo mode"
    refute html =~ "Demo User"
    assert html =~ character.name
  end

  test "a session user without a character row is sent home, not into the demo", %{conn: conn} do
    conn =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => 999_999, "name" => "Ghost"}
      })

    assert {:error, {:redirect, %{to: "/", flash: flash}}} = live(conn, ~p"/dashboard")
    assert flash["error"] =~ "Session expired"
  end

  test "the first login asks to claim admin", %{conn: conn, character: character} do
    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ "No admin is configured"
    assert has_element?(view, "#claim-admin-modal")
    assert view |> element("#claim-admin-modal") |> render() =~ "modal-backdrop"
    assert has_element?(view, "#claim-admin-banner")
  end

  test "deferring the admin prompt keeps the banner", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#claim-admin-modal button", "Later") |> render_click()

    refute has_element?(view, "#claim-admin-modal")
    assert has_element?(view, "#claim-admin-banner")
    refute Accounts.get_character(character.id).is_admin
  end

  test "claiming admin promotes the character and unlocks mask administration", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = view |> element("#claim-admin-modal button", "Make admin") |> render_click()

    assert html =~ "You are now an admin"
    refute has_element?(view, "#claim-admin-modal")
    refute has_element?(view, "#claim-admin-banner")
    assert Accounts.get_character(character.id).is_admin

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "admin"})
    assert html =~ "Mask administration"
  end

  test "non-admins see no prompt once an admin exists", %{conn: conn, character: character} do
    {:ok, _admin} = Accounts.upsert_character(%{eve_id: 43_000, name: "Existing", is_admin: true})

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    refute html =~ "No admin is configured"
    refute has_element?(view, "#claim-admin-modal")
    refute has_element?(view, "#claim-admin-banner")
  end

  test "claiming fails when another character became admin first", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _faster} = Accounts.upsert_character(%{eve_id: 43_000, name: "Faster", is_admin: true})

    html = view |> element("#claim-admin-banner button") |> render_click()

    assert html =~ "An admin already exists"
    refute Accounts.get_character(character.id).is_admin
  end

  test "admins never see the admin prompt", %{conn: conn, character: character} do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})

    {:ok, _view, html} = live(login(conn, admin), ~p"/dashboard")

    refute html =~ "No admin is configured"
  end

  test "another character keeps the admin settings once an admin exists", %{
    conn: conn,
    character: character
  } do
    {:ok, _admin} =
      Accounts.upsert_character(%{
        eve_id: character.eve_id,
        name: character.name,
        owner_hash: "shared-account",
        is_admin: true
      })

    {:ok, alt} =
      Accounts.upsert_character(%{
        eve_id: 43_100,
        name: "Account Alt",
        owner_hash: "other-account"
      })

    {:ok, view, _html} = live(login(conn, alt), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "admin"})

    assert html =~ "Mask administration"
  end

  test "widgets settings tab hides unchecked widgets and keeps the settings panel", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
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

    view |> element("#settings-button") |> render_click()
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
    refute has_element?(view, "#theme-container-mapper")

    for theme <- ~w(light dark native native-dark eve ztripwire wanderer) do
      refute core =~ ~s|id="theme-button-#{theme}"|
      refute pirate =~ ~s|id="theme-button-#{theme}"|
    end
  end

  test "settings are per character", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "widgets"})
    view |> element("#toggle-widget-notes") |> render_click()

    refute has_element?(view, "#notes")
    refute Settings.get(character).widget_notes

    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_100, name: "Alt Character"})
    assert Settings.get(other).widget_notes

    {:ok, other_view, _html} = live(login(conn, other), ~p"/dashboard")

    assert has_element?(other_view, "#notes")

    other_view |> element("#settings-button") |> render_click()
    render_click(other_view, "settings-tab", %{"tab" => "widgets"})
    assert has_element?(other_view, "#toggle-widget-notes[checked]")
  end

  test "layouts settings tab lists core layouts without remove controls", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})

    assert has_element?(view, "#layout-core-default")
    assert has_element?(view, "#layout-core-map-focus")
    assert has_element?(view, "#layout-core-signatures-focus")
    assert has_element?(view, "#layout-core-compact")
    assert has_element?(view, "#apply-layout-core-default")
    refute has_element?(view, "#remove-layout-core-default")
    assert has_element?(view, "#no-saved-layouts")
    assert render(view) =~ "Map Focus"
  end

  test "applying a layout moves widgets, hides widgets and persists the choice", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#signatures")
    assert has_element?(view, "#map[gs-y='12']")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})
    view |> element("#apply-layout-core-map-focus") |> render_click()

    assert has_element?(view, "#map[gs-y='0']")
    refute has_element?(view, "#signatures")
    assert Layouts.active_layout(character) == "core:map-focus"
    assert render(view) =~ "Active"

    {:ok, reloaded, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(reloaded, "#map[gs-y='0']")
    refute has_element?(reloaded, "#signatures")
  end

  test "saving the current layout stores positions and visibility", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})

    view |> element("#save-layout-form") |> render_submit(%{"name" => "Wide"})

    widgets = %{
      "system" => %{"x" => 0, "y" => 0, "w" => 6, "h" => 4},
      "notes" => %{"x" => 6, "y" => 0, "w" => 6, "h" => 4},
      "signatures" => %{"x" => 0, "y" => 4, "w" => 12, "h" => 6},
      "map" => %{"x" => 0, "y" => 10, "w" => 12}
    }

    view |> element("#grid-stack") |> render_hook("layout-captured", %{"widgets" => widgets})

    assert [layout] = Layouts.list_saved(character)
    assert layout.name == "Wide"
    assert has_element?(view, "#layout-saved-#{layout.id}")
    assert has_element?(view, "#apply-layout-saved-#{layout.id}")
    assert has_element?(view, "#remove-layout-saved-#{layout.id}")
    assert Layouts.active_layout(character) == "saved:#{layout.id}"
    assert render(view) =~ "Active"
  end

  test "saving a layout with a duplicate name shows an error", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, _layout} = Layouts.save_layout(character, "Wide", Layouts.default_widgets())

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})
    view |> element("#save-layout-form") |> render_submit(%{"name" => "Wide"})
    view |> element("#grid-stack") |> render_hook("layout-captured", %{"widgets" => %{}})

    assert render(view) =~ "name has already been taken"
    assert length(Layouts.list_saved(character)) == 1
  end

  test "only saved layouts can be removed", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, layout} = Layouts.save_layout(character, "Wide", Layouts.default_widgets())

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})

    view |> element("#remove-layout-saved-#{layout.id}") |> render_click()

    assert Layouts.list_saved(character) == []
    assert has_element?(view, "#no-saved-layouts")

    render_click(view, "delete-layout", %{"id" => "core:default"})

    assert render(view) =~ "Core layouts cannot be removed"
    assert has_element?(view, "#layout-core-default")
  end

  test "changing widgets clears the active layout marker", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})
    view |> element("#apply-layout-core-map-focus") |> render_click()
    assert Layouts.active_layout(character) == "core:map-focus"

    render_click(view, "settings-tab", %{"tab" => "widgets"})
    view |> element("#toggle-widget-signatures") |> render_click()

    assert Layouts.active_layout(character) == nil
  end

  test "dragging and resizing widgets remembers the arrangement across reloads", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})
    view |> element("#apply-layout-core-map-focus") |> render_click()
    assert Layouts.active_layout(character) == "core:map-focus"

    widgets = %{
      "system" => %{"x" => 0, "y" => 0, "w" => 6, "h" => 5},
      "notes" => %{"x" => 6, "y" => 0, "w" => 6, "h" => 5},
      "signatures" => %{"x" => 0, "y" => 5, "w" => 12, "h" => 7},
      "map" => %{"x" => 0, "y" => 12, "w" => 12}
    }

    view |> element("#grid-stack") |> render_hook("layout-changed", %{"widgets" => widgets})

    assert Layouts.active_layout(character) == nil
    stored = Settings.get(character).widget_layout
    assert stored["system"]["x"] == 0
    assert stored["system"]["h"] == 5
    assert stored["signatures"]["h"] == 7
    assert stored["map"]["w"] == 12
    assert stored["map"]["h"] == Layouts.default_widgets()["map"]["h"]

    {:ok, reloaded, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(reloaded, "#system-container[gs-x='0'][gs-w='6'][gs-h='5']")
    assert has_element?(reloaded, "#notes[gs-x='6']")
    assert has_element?(reloaded, "#signatures[gs-y='5']")
    assert has_element?(reloaded, "#map[gs-y='12']")
  end

  test "reset layout restores default positions, sizes and visibility", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "layouts"})
    view |> element("#apply-layout-core-map-focus") |> render_click()
    refute has_element?(view, "#signatures")

    assert has_element?(view, "#reset-layout")
    view |> element("#reset-layout") |> render_click()

    assert has_element?(view, "#system-container[gs-x='1'][gs-w='5']")
    assert has_element?(view, "#signatures[gs-x='1'][gs-y='6']")
    assert has_element?(view, "#map[gs-y='12']")
    assert Settings.get(character).widget_layout == nil
    assert Layouts.active_layout(character) == nil
    assert Settings.get(character).widget_signatures
    assert render(view) =~ "Layout reset to Default"
    refute render(view) =~ "Active"
  end

  test "settings survive switching masks", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other_mask} =
      Masks.create_mask(%{
        name: "Second",
        kind: "corporation",
        owner_character_id: character.id,
        eve_owner_id: 90_001
      })

    {:ok, _} = Masks.add_membership(other_mask, character)
    {:ok, _} = Mapping.create_map(%{name: "Home", mask_id: other_mask.id})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "widgets"})
    view |> element("#toggle-widget-map") |> render_click()
    refute has_element?(view, "#chain-map")

    view
    |> element("#mask-card-#{other_mask.id} button[phx-click='switch-mask']")
    |> render_click()

    refute has_element?(view, "#chain-map")
    refute Settings.get(character).widget_map
  end

  test "persisted layout and scale apply on the next mount", %{conn: conn, character: character} do
    {:ok, _} =
      Settings.update(character, %{map_layout: "bottom", map_scale: 150, widget_notes: false})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, mask} = Masks.ensure_personal_mask(character)
    [map] = Mapping.list_maps_for_mask(mask.id)
    systems = map |> Mapping.list_chain_systems(Settings.get(character).show_all)

    home = Enum.find(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))

    node = view |> element("#node-#{home.id}") |> render()

    assert node =~ ", 590.0)"
    refute has_element?(view, "#notes")

    zoom = Mapping.default_zoom() * 150 / 100
    {pan_x, pan_y} = Mapping.home_center(systems, map, zoom)
    {view_w, view_h} = Mapping.view_size(zoom)

    assert view |> element("#chain-map") |> render() =~
             ~s|viewBox="#{pan_x} #{pan_y} #{view_w} #{view_h}"|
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

  test "mounts with session character and provisions a personal map", %{
    conn: conn,
    character: character
  } do
    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ "Kariyo Astrien"
    assert has_element?(view, "#grid-stack")

    mask = Masks.ensure_personal_mask(character) |> elem(1)
    [map] = Mapping.list_maps_for_mask(mask.id)
    assert map.name == "Home"
  end

  test "the portrait toggles on-chain visibility and the whole row toggles tracking", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("button[phx-click='toggle-ship-visibility'][phx-value-id='#{character.id}']")
    |> render_click()

    assert %{ship_on_chain: false, character_on_chain: true} =
             Accounts.get_character(character.id)

    view
    |> element("button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}']")
    |> render_click()

    assert %{ship_on_chain: false, character_on_chain: false} =
             Accounts.get_character(character.id)

    view
    |> element("button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}']")
    |> render_click()

    assert %{ship_on_chain: false, character_on_chain: true, tracked: true} =
             Accounts.get_character(character.id)

    view
    |> element("button[phx-click='toggle-character-tracked'][phx-value-id='#{character.id}']")
    |> render_click()

    assert %{tracked: false} = Accounts.get_character(character.id)

    view
    |> element("button[phx-click='toggle-character-tracked'][phx-value-id='#{character.id}']")
    |> render_click()

    assert %{tracked: true} = Accounts.get_character(character.id)
  end

  test "character dropdown toggles visibility from the portrait and tracking from the option", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    nav = view |> element("nav") |> render()

    assert nav =~
             ~r/toggle-ship-visibility.*toggle-character-visibility.*toggle-character-tracked/s

    refute nav =~ "size-4 rounded-full"

    assert has_element?(
             view,
             "button[phx-click='toggle-ship-visibility'][phx-value-id='#{character.id}']"
           )

    assert has_element?(
             view,
             "button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}'] img"
           )

    assert has_element?(
             view,
             "nav button[phx-click='toggle-character-tracked'][phx-value-id='#{character.id}']"
           )
  end

  defp setup_with_system(%{character: character}, system_name) do
    {:ok, mask} = Masks.ensure_personal_mask(character)

    map =
      case Mapping.list_maps_for_mask(mask.id) do
        [] -> elem(Mapping.create_map(%{name: "Home", mask_id: mask.id}), 1)
        [existing | _] -> existing
      end

    {:ok, system} = Mapping.add_system_to_map(map, %{solar_system_id: 1, name: system_name})
    {mask, map, system}
  end

  defp view_pos(map, system_id) do
    Map.fetch!(Mapping.view_positions(map), system_id)
  end

  defp seed_catalog(entries) do
    Systems.Catalog.put_systems(entries)
    on_exit(fn -> Systems.Catalog.clear() end)
  end

  defp seed_gates(links) do
    Gates.put_stargates(links)
    on_exit(fn -> Gates.clear() end)
  end

  defp column_keys(html) do
    ~r/data-column="([a-z]+)"/
    |> Regex.scan(html, capture: :all_but_first)
    |> List.flatten()
  end

  defp at(html, text) do
    {position, _length} = :binary.match(html, text)
    position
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
    assert NaiveDateTime.compare(updated.inserted_at, sig.inserted_at) == :eq

    assert NaiveDateTime.diff(updated.expires_at, NaiveDateTime.utc_now(), :second) in 14_390..14_400

    assert updated.type_name == "Unstable Wormhole (K162)"

    connection = Mapping.connection_between(map.mask_id, system.id, far.id)
    assert connection.mass_status == "critical"
    assert connection.time_status == "critical"

    assert [%Mapping.Signature{sig_id: "DEF-456"}] = Mapping.list_signatures(far.id)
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

    view
    |> render_click("global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })

    html = render(view)
    assert html =~ "NEW-002"
    assert html =~ "stale-toast"
    assert html =~ "OLD-001"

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

  test "dismissing the stale toast keeps missing signatures", %{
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

    view |> element("#stale-toast button[phx-click='dismiss-stale']") |> render_click()

    html = render(view)
    refute html =~ "stale-toast"
    assert html =~ "OLD-001"
    assert html =~ "NEW-002"
    assert length(Mapping.list_signatures(system.id)) == 2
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
    {system_x, system_y} = view_pos(map, system.id)

    assert_push_event(view, "reset-pan", %{x: x, y: y})
    assert_in_delta x, system_x + node_w / 2 - 625.0, 0.001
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

  test "map nodes show class above name with signature code below", %{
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
          type_name: "Unstable Wormhole (K162)"
        },
        character
      )

    {:ok, _view, html} = live(login(conn, character), ~p"/dashboard")

    [_, node_html] = String.split(html, ~s|<g id="node-#{system.id}"|, parts: 2)
    node_html = String.slice(node_html, 0, 2000)

    {class_pos, _} = :binary.match(node_html, "C3")
    {name_pos, _} = :binary.match(node_html, "J150321")
    {sig_pos, _} = :binary.match(node_html, "AAA-111")
    assert class_pos < name_pos
    assert name_pos < sig_pos
    refute node_html =~ "K162"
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
        %{sig_id: "ABC-123", site_type: "wormhole", type_name: "Unstable Wormhole (K162)"},
        character
      )

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute render(view) =~ "sig-modal"

    view
    |> element("#chain-map text[phx-click='open-node-signature']", "ABC-123")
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
    refute map_html =~ "open-node-signature"
    refute map_html =~ "ABC-123"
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
    assert sig_modal =~ ~s|phx-hook="DraggableModal"|
    refute sig_modal =~ "modal-backdrop"

    view |> element("#map-edit") |> render_click()

    map_modal = view |> element("#map-modal") |> render()
    assert map_modal =~ ~s|phx-hook="DraggableModal"|
    refute map_modal =~ "modal-backdrop"
    refute render(view) =~ "sig-modal"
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

  test "favorite leaves root at the k-space system nearest the home", %{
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
    refute html =~ "2 from Amarr"

    positions = Mapping.view_positions(map)
    {_jita_x, jita_y} = Map.fetch!(positions, jita.id)
    {_home_x, home_y} = Map.fetch!(positions, home.id)
    assert jita_y < home_y
    assert render(view) =~ ~r/data-guide-y="#{jita_y + 44.0}"[^>]*>\s*0\s*</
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
    assert container =~ "Blue loot buyer: 2j from"
    assert container =~ "Hirtamon"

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

  test "default layout arranges the tree from the top", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 0.0, y: 300.0})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element("#settings-button")
    |> render_click()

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

    view |> element("#settings-button") |> render_click()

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

  test "map settings line weight changes edge width", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, _link, _new?} =
      Mapping.upsert_connection(map.mask_id, system.id, other.id, %{hole_type: "B274"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    html =
      view
      |> element(~s|#settings-widget form[phx-change="line-weight"]|)
      |> render_change(%{weight: "4"})

    assert html =~ ~s|stroke-width="5"|
    assert Settings.get(character).line_weight == 4
  end

  test "map settings background sets the map backdrop", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    html =
      view
      |> element(~s|#settings-widget form[phx-change="map-background"]|)
      |> render_change(%{background: "https://example.com/map-bg.jpg"})

    assert html =~ "background-image"
    assert html =~ "https://example.com/map-bg.jpg"
    assert Settings.get(character).map_background == "https://example.com/map-bg.jpg"
  end

  test "map settings node spacing relays out the tree", %{conn: conn, character: character} do
    {_mask, map, system} = setup_with_system(%{character: character}, "J150321")

    {:ok, other} =
      Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322", x: 300.0, y: 200.0})

    {:ok, _link, _new?} = Mapping.upsert_connection(map.mask_id, system.id, other.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert elem(view_pos(map, other.id), 1) == 220.0

    view |> element("#settings-button") |> render_click()

    view
    |> element(~s|#settings-widget form[phx-change="node-spacing"]|)
    |> render_change(%{spacing: "200"})

    assert elem(view_pos(map, other.id), 1) == 380.0
    assert Settings.get(character).node_spacing == 200
  end

  test "map settings node corners change the node rounding", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, html} = live(login(conn, character), ~p"/dashboard")

    assert html =~ ~s|rx="44.0"|

    view |> element("#settings-button") |> render_click()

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
  end

  test "map settings scale pushes a zoom event", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    view
    |> element(~s|#settings-widget form[phx-change="map-scale"]|)
    |> render_change(%{scale: "150"})

    assert_push_event(view, "map-zoom", %{zoom: 1.5})
    assert Settings.get(character).map_scale == 150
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
               map_background: "https://example.com/map-bg.jpg"
             })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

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
    assert settings.map_background == nil

    refute html =~ "background-image"
    assert html =~ ~s|rx="44.0"|
    assert elem(view_pos(map, other.id), 1) == 220.0
    assert_push_event(view, "reset-pan", %{zoom: 0.8, force: true})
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
               map_background: "https://example.com/map-bg.jpg"
             })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#toggle-lock") |> render_click()
    assert render(view) =~ ~s|data-locked="true"|

    view |> element("#settings-button") |> render_click()
    view |> element("#reset-map-settings") |> render_click()

    settings = Settings.get(character)
    assert settings.map_layout == "top"
    assert settings.node_spacing == 100
    assert settings.map_scale == 100
    assert settings.map_background == nil
    assert render(view) =~ ~s|data-locked="true"|
    assert_push_event(view, "reset-pan", %{zoom: 0.8, force: true})
  end

  test "top bar renders ESI fallbacks and grid lock toggles", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/dashboard")

    assert html =~ "24317"
    refute html =~ "Down"
    assert html =~ "sticky"
    assert html =~ ~s|id="lock-button"|
    assert html =~ ~s|data-grid-locked="true"|

    view |> element("#lock-button") |> render_click()
    assert render(view) =~ ~s|data-grid-locked="false"|

    view |> element("#lock-button") |> render_click()
    assert render(view) =~ ~s|data-grid-locked="true"|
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

  test "typing in system search sends nothing until submit", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")

    refute html =~ ~s|phx-change="system-search"|
    assert html =~ ~s|phx-submit="system-search-submit"|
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

  test "refresh-thera falls back to the Thera node when EVE-Scout is unavailable", %{
    conn: conn,
    character: character
  } do
    {mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()
    html = view |> element("#refresh-thera") |> render_click()

    assert html =~ "EVE-Scout is unavailable"
    assert Mapping.get_system_by_solar(mask.id, Mapping.thera_solar_system_id())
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

  test "known space reveals detached chains at level 0", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, map} = Mapping.update_map(map, %{home_solar_system_id: 1, home_name: "J150321"})

    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, detached} = Mapping.add_system_to_map(map, %{solar_system_id: 3, name: "J150323"})
    {:ok, lone} = Mapping.add_system_to_map(map, %{solar_system_id: 4, name: "J150324"})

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

  test "the edit map modal renames the map and its tab", %{conn: conn, character: character} do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()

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

  test "the edit map modal rejects a blank map name", %{conn: conn, character: character} do
    {_mask, map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#map-edit") |> render_click()

    view
    |> element("#map-modal form[phx-submit='save-map-settings']")
    |> render_submit(%{"map" => %{"name" => "   ", "home" => "J150321"}})

    assert render(view) =~ "name can&#39;t be blank"
    assert has_element?(view, "#map-modal")
    assert Mapping.get_map!(map.id).name == "Home"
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

  test "deleting the only map restores the default Jita map", %{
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
    assert Enum.any?(Mapping.list_systems(restored.mask_id), &(&1.name == "Jita"))

    html = render(view)
    assert html =~ "Deleted Home"
    assert html =~ "Jita"
    assert has_element?(view, "#chainTabs button[title='Home']")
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

  test "only the home map renders until known space is enabled", %{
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
    assert has_element?(all_view, "#node-#{orphan.id}")
  end

  test "layout reloads connections so edges follow the new node positions", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})
    {:ok, link, _} = Mapping.upsert_connection(map.mask_id, home.id, child.id)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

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

  test "connection lines use the wormhole jump mass color", %{
    conn: conn,
    character: character
  } do
    {_mask, map, home} = setup_with_system(%{character: character}, "J150321")
    {:ok, child} = Mapping.add_system_to_map(map, %{solar_system_id: 2, name: "J150322"})

    {:ok, link, _} =
      Mapping.upsert_connection(map.mask_id, home.id, child.id, %{hole_type: "V753"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    path = view |> element("#connection-#{link.id}") |> render()

    assert path =~ "--class-ink: #ffb060"
    assert path =~ ~s(class="class-ink-stroke")
  end

  test "map-layout rearranges the tree", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    view
    |> element(~s|#settings-widget form[phx-change="map-layout"]|)
    |> render_change(%{layout: "bottom"})

    {:ok, mask} = Masks.ensure_personal_mask(character)
    [map] = Mapping.list_maps_for_mask(mask.id)

    home = Enum.find(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))

    node = view |> element("#node-#{home.id}") |> render()

    assert node =~ ", 590.0)"
    refute node =~ ", 60.0)"
    assert Settings.get(character).map_layout == "bottom"
  end

  test "demo user is admin and sees the Admin settings tab", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    assert render(view) =~ "Admin"
    assert render(view) =~ "Mask administration"
  end

  test "admin tab shows the metrics link when dev routes are enabled", %{conn: conn} do
    previous = Application.get_env(:ztripwire, :dev_routes)
    Application.put_env(:ztripwire, :dev_routes, true)

    try do
      {:ok, view, _html} = live(conn, ~p"/dashboard")

      view |> element("#settings-button") |> render_click()

      html = render(view)

      assert html =~ "Developer tools"
      assert html =~ ~s|href="/dev/dashboard"|
      assert html =~ "Metrics"
    after
      if is_nil(previous) do
        Application.delete_env(:ztripwire, :dev_routes)
      else
        Application.put_env(:ztripwire, :dev_routes, previous)
      end
    end
  end

  test "admin tab hides the metrics link without dev routes", %{conn: conn} do
    refute Application.get_env(:ztripwire, :dev_routes)

    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    refute render(view) =~ ~s|href="/dev/dashboard"|
  end

  test "non-admin characters do not see the Admin tab and are rejected", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    refute render(view) =~ "Mask administration"
    refute render(view) =~ "Branding"

    html = render_click(view, "settings-tab", %{"tab" => "admin"})

    assert html =~ "Admin access required"

    html = render_click(view, "set-branding", %{"corporation_id" => ""})

    assert html =~ "Admin access required"
  end

  test "admin selects the branding corporation", %{conn: conn, character: character} do
    {:ok, admin} =
      Accounts.update_character(character, %{
        is_admin: true,
        corporation_id: 98_000_311,
        corporation_name: "Branding Corp"
      })

    {:ok, _alt} =
      Accounts.upsert_character(%{
        eve_id: 42_311,
        name: "Branding Alt",
        corporation_id: 98_000_312,
        corporation_name: "Alt Branding Corp"
      })

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    assert page_title(view) == "Branding Corp"

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "admin"})

    assert has_element?(view, "#branding-form option[value='98000312']", "Alt Branding Corp")

    html = view |> element("#branding-form") |> render_change(%{"corporation_id" => "98000312"})

    assert html =~ "Branding set to Alt Branding Corp"
    assert page_title(view) == "Alt Branding Corp"
    assert Accounts.branding().corporation_id == 98_000_312

    html = view |> element("#branding-form") |> render_change(%{"corporation_id" => ""})

    assert html =~ "Branding reset to zTripwire"
    assert page_title(view) == "zTripwire"
    assert Accounts.branding() == nil
  end

  test "admin can add and remove mask members", %{conn: conn, character: character} do
    {:ok, admin} =
      Accounts.upsert_character(%{
        eve_id: character.eve_id,
        is_admin: true,
        corporation_id: 123_001,
        corporation_name: "Test Corp"
      })

    {:ok, mask} = Masks.ensure_corporation_mask(admin)
    {:ok, _} = Masks.add_membership(mask, admin)

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()

    html =
      view
      |> element(~s|#admin-mask-#{mask.id} form[phx-submit="add-mask-member"]|)
      |> render_submit(%{"mask_id" => mask.id, "eve_id" => "555001", "name" => "New Member"})

    assert html =~ "Added New Member"

    member = Accounts.get_character_by_eve_id(555_001)
    assert Masks.member?(mask, member)

    html =
      render_click(view, "remove-mask-member", %{
        "mask_id" => mask.id,
        "character_id" => member.id
      })

    assert html =~ "Removed New Member"
    refute Masks.member?(mask, member)
  end

  test "admin can add and remove mask corporations", %{conn: conn, character: character} do
    {:ok, admin} =
      Accounts.upsert_character(%{
        eve_id: character.eve_id,
        is_admin: true,
        corporation_id: 123_001,
        corporation_name: "Test Corp"
      })

    {:ok, mask} = Masks.ensure_corporation_mask(admin)
    {:ok, _} = Masks.add_membership(mask, admin)

    {:ok, _other} =
      Accounts.upsert_character(%{
        eve_id: 123_202,
        name: "Second Corp Pilot",
        corporation_id: 123_202,
        corporation_name: "Second Corp"
      })

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "admin"})

    html =
      view
      |> element(~s|#admin-mask-#{mask.id} form[phx-submit="add-mask-corporation"]|)
      |> render_submit(%{
        "mask_id" => mask.id,
        "corporation_id" => "123202",
        "name" => "Second Corp"
      })

    assert html =~ "Added Second Corp"

    assert Enum.any?(
             Masks.list_mask_corporations(mask.id),
             &(&1.corporation_id == 123_202 and &1.name == "Second Corp")
           )

    html =
      render_click(view, "remove-mask-corporation", %{
        "mask_id" => mask.id,
        "corporation_id" => 123_202
      })

    assert html =~ "Removed corporation"
    refute Enum.any?(Masks.list_mask_corporations(mask.id), &(&1.corporation_id == 123_202))
  end

  test "admin hides corporation members from the character list", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} =
      Accounts.upsert_character(%{
        eve_id: character.eve_id,
        is_admin: true,
        corporation_id: 123_001,
        corporation_name: "Test Corp"
      })

    {:ok, mate} =
      Accounts.upsert_character(%{
        eve_id: 123_203,
        name: "Corp Mate",
        corporation_id: 123_001,
        corporation_name: "Test Corp"
      })

    {:ok, outsider} = Accounts.upsert_character(%{eve_id: 123_204, name: "Outside Pilot"})
    {:ok, mask} = Masks.ensure_corporation_mask(admin)
    {:ok, _} = Masks.add_membership(mask, mate)
    {:ok, _} = Masks.add_membership(mask, outsider)

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "admin"})

    card = view |> element("#admin-mask-#{mask.id}") |> render()

    refute card =~ "Corp Mate"
    assert card =~ "Outside Pilot"
  end

  test "admin tab hides membership fields on the public mask", %{conn: conn, character: character} do
    {:ok, admin} =
      Accounts.upsert_character(%{
        eve_id: character.eve_id,
        is_admin: true,
        corporation_id: 123_001,
        corporation_name: "Test Corp"
      })

    {:ok, public} = Masks.ensure_public_mask()
    {:ok, corporation} = Masks.ensure_corporation_mask(admin)

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "admin"})

    refute has_element?(view, ~s|#admin-mask-#{public.id} form[phx-submit="add-mask-member"]|)

    refute has_element?(
             view,
             ~s|#admin-mask-#{public.id} form[phx-submit="add-mask-corporation"]|
           )

    public_card = view |> element("#admin-mask-#{public.id}") |> render()
    refute public_card =~ "Characters"
    refute public_card =~ "Corporations"

    assert has_element?(
             view,
             ~s|#admin-mask-#{corporation.id} form[phx-submit="add-mask-member"]|
           )

    assert has_element?(
             view,
             ~s|#admin-mask-#{corporation.id} form[phx-submit="add-mask-corporation"]|
           )
  end

  test "demo admin manages mask members in memory", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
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

  test "the A button toggles auto-mapper for the tracked character", %{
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

    refute Accounts.get_character(character.id).automapper
    assert Accounts.get_character(other.id).automapper
    assert Accounts.get_character(untracked.id).automapper
    assert render(view) =~ "Auto-mapper off for 1 character"

    view |> element("#toggle-automapper") |> render_click()

    assert Accounts.get_character(character.id).automapper
    assert render(view) =~ "Auto-mapper on for 1 character"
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

    refute view |> element("#signature-columns") |> render() =~ ~s(aria-sort="ascending")
    refute view |> element("#signature-columns") |> render() =~ ~s(aria-sort="descending")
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

  test "topbar character dropdown adds and removes characters", %{
    conn: conn,
    character: character
  } do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      {:ok, other} = Accounts.upsert_character(%{eve_id: 43_000, name: "Second Char"})

      session =
        Plug.Test.init_test_session(conn, %{
          "current_user" => %{"id" => character.eve_id, "name" => character.name},
          "character_ids" => [character.eve_id, other.eve_id]
        })

      {:ok, view, html} = live(session, ~p"/dashboard")

      assert html =~ "Add character"

      assert has_element?(
               view,
               "nav button[phx-click='toggle-character-tracked'][phx-value-id='#{other.id}']"
             )

      refute has_element?(view, "nav button[phx-click='remove-character']")

      assert html =~ "Manage masks"

      view |> element("#settings-button") |> render_click()
      render_click(view, "settings-tab", %{"tab" => "account"})

      view
      |> element(~s|#character-card-#{other.id} button[title="Remove Second Char"]|)
      |> render_click()

      html = render(view)
      assert html =~ "Removed Second Char"
      refute html =~ "Remove Second Char"

      assert html =~ character.name
      assert Accounts.get_character(other.id) == nil
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "restores every stored character when the session names only one", %{
    conn: conn,
    character: character
  } do
    {:ok, main} =
      Accounts.update_character(character, %{owner_hash: "restored-account"})

    {:ok, alt} =
      Accounts.upsert_character(%{
        eve_id: 43_050,
        name: "Account Alt",
        owner_hash: "restored-account"
      })

    {:ok, foreign} =
      Accounts.upsert_character(%{
        eve_id: 43_060,
        name: "Foreign Char",
        owner_hash: "foreign-account"
      })

    {:ok, view, html} = live(login(conn, main), ~p"/dashboard")

    assert html =~ "Account Alt"
    assert html =~ "Foreign Char"

    assert has_element?(
             view,
             "nav button[phx-click='toggle-character-tracked'][phx-value-id='#{alt.id}']"
           )

    assert has_element?(
             view,
             "nav button[phx-click='toggle-character-tracked'][phx-value-id='#{foreign.id}']"
           )

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~ "Account Alt"
    assert html =~ "Foreign Char"
  end

  test "removing an unknown character is rejected", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = render_click(view, "remove-character", %{"id" => 999_999})

    assert html =~ "Character not found"
    assert Accounts.get_character(character.id) != nil
  end

  test "removing a character only prunes its own corporation mask", %{
    conn: conn,
    character: character
  } do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_400_002,
        corporation_name: "Staying Corp"
      })

    {:ok, other} =
      Accounts.upsert_character(%{
        eve_id: 43_300,
        name: "Corp Mate",
        corporation_id: 98_400_001,
        corporation_name: "Leaving Corp"
      })

    {:ok, staying_mask} = Masks.ensure_corporation_mask(character)
    {:ok, leaving_mask} = Masks.ensure_corporation_mask(other)

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element(~s|#character-card-#{other.id} button[title="Remove Corp Mate"]|)
    |> render_click()

    assert Accounts.get_character(other.id) == nil
    assert Masks.get_mask(leaving_mask.id) == nil
    assert Masks.get_mask(staying_mask.id) != nil
  end

  test "manage masks opens settings on the account tab", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute has_element?(view, "#settings-widget")

    view
    |> element(~s|button[title="Manage masks"]|)
    |> render_click()

    assert has_element?(view, "#settings-widget")
    assert render(view) =~ "Masks"
  end

  test "admin creates a members-only mask from the account tab", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    current_mask = view |> element("#topbar-mask") |> render()

    view |> element("button[phx-click='toggle-new-mask']") |> render_click()

    html =
      view
      |> element("#new-mask-form")
      |> render_submit(%{"name" => "Members Ops", "corporation_id" => ""})

    assert html =~ "Created Members Ops"
    assert view |> element("#topbar-mask") |> render() == current_mask

    mask = Enum.find(Masks.list_masks(), &(&1.name == "Members Ops"))
    assert mask.kind == "custom"
    assert Masks.member?(mask, admin)
    assert has_element?(view, "#mask-card-#{mask.id}")
  end

  test "admin creates a corporation mask from the account tab", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})
    view |> element("button[phx-click='toggle-new-mask']") |> render_click()

    html =
      view
      |> element("#new-mask-form")
      |> render_submit(%{"name" => "Corp Ops", "corporation_id" => "98500200"})

    assert html =~ "Created Corp Ops"

    mask = Enum.find(Masks.list_masks(), &(&1.name == "Corp Ops"))
    assert mask.kind == "corporation"
    assert mask.eve_owner_id == 98_500_200
  end

  test "admin attaches and removes a corporation from the admin tab", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})
    {:ok, mask} = Masks.create_mask(%{name: "Scoped Ops", kind: "custom"})
    {:ok, _} = Masks.add_membership(mask, admin)

    {:ok, member} =
      Accounts.upsert_character(%{
        eve_id: 43_600,
        name: "Corp Mate",
        corporation_id: 98_500_210,
        corporation_name: "Ops Corp"
      })

    {:ok, outsider} =
      Accounts.upsert_character(%{
        eve_id: 43_601,
        name: "Other Pilot",
        corporation_id: 98_500_211,
        corporation_name: "Other Corp"
      })

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "admin"})

    html =
      view
      |> element("#admin-mask-#{mask.id} form[phx-submit='add-mask-corporation']")
      |> render_submit(%{
        "mask_id" => mask.id,
        "corporation_id" => "98500210",
        "name" => "Ops Corp"
      })

    assert html =~ "Added Ops Corp"
    assert Masks.get_mask(mask.id).kind == "corporation"
    assert Masks.get_mask(mask.id).eve_owner_id == 98_500_210

    member_ids = [member] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    outsider_ids = [outsider] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)

    assert mask.id in member_ids
    refute mask.id in outsider_ids

    view
    |> element("#admin-mask-#{mask.id} button[phx-click='remove-mask-corporation']")
    |> render_click()

    assert Masks.get_mask(mask.id).kind == "custom"
    assert is_nil(Masks.get_mask(mask.id).eve_owner_id)

    member_ids = [member] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    refute mask.id in member_ids
  end

  test "public masks reach every character and the admin can delete them", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_700, name: "Other Character"})
    {:ok, public} = Masks.ensure_public_mask()

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => admin.eve_id, "name" => admin.name},
        "character_ids" => [admin.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    assert has_element?(
             view,
             ~s|button[phx-click="switch-mask"][phx-value-id="#{public.id}"]|
           )

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert has_element?(view, "#mask-card-#{public.id}")
    assert has_element?(view, "#mask-card-#{public.id} .badge-warning")

    render_click(view, "delete-mask", %{"id" => public.id})

    assert Masks.get_mask(public.id) == nil
    refute has_element?(view, "#mask-card-#{public.id}")
  end

  test "switching demo masks and map tabs recenters the map", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    render_click(view, "switch-mask", %{"id" => "3"})
    assert_push_event(view, "reset-pan", %{x: _, y: _, zoom: _})

    render_click(view, "switch-mask", %{"id" => "2"})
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

    checks = [{"3", 7, "Thera"}, {"4", 8, "J150500"}, {"2", 6, "Jita"}]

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

    view |> element("#settings-button") |> render_click()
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

    assert view |> element("#topbar-mask") |> render() =~ "Private"

    render_click(view, "switch-mask", %{"id" => "3"})

    assert view |> element("#topbar-mask") |> render() =~ "Public"
    assert render(view) =~ "Thera"

    render_click(view, "switch-mask", %{"id" => "4"})

    assert view |> element("#topbar-mask") |> render() =~ "Demo Corporation"
    assert render(view) =~ "J150500"
  end

  test "topbar mask dropdown shows the selected mask name", %{conn: conn, character: character} do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_000_001,
        corporation_name: "Test Corp"
      })

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    personal = Enum.find(Masks.list_masks_for_character(character.id), &(&1.kind == "personal"))

    corporation =
      Enum.find(
        Masks.list_masks_for_characters([character]),
        &(&1.kind == "corporation")
      )

    assert view |> element("#topbar-mask") |> render() =~ personal.name

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{corporation.id}"]|)
    |> render_click()

    assert view |> element("#topbar-mask") |> render() =~ "Test Corp"
  end

  test "topbar mask dropdown hides masks the session does not own", %{
    conn: conn,
    character: character
  } do
    {:ok, other_mask} =
      Masks.create_mask(%{
        name: "Other Corp",
        kind: "corporation",
        eve_owner_id: 98_999_999
      })

    demo_mask = Ztripwire.TestFixtures.demo_mask()

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    refute Enum.any?(Masks.list_masks_for_characters([character]), &(&1.id == other_mask.id))

    refute has_element?(
             view,
             ~s|button[phx-click="switch-mask"][phx-value-id="#{other_mask.id}"]|
           )

    refute has_element?(
             view,
             ~s|button[phx-click="switch-mask"][phx-value-id="#{demo_mask.id}"]|
           )

    render_click(view, "switch-mask", %{"id" => to_string(other_mask.id)})

    assert render(view) =~ "Mask not found"
    assert view |> element("#topbar-mask") |> render() =~ "Private"

    view |> element("#settings-button") |> render_click()
    refute has_element?(view, "#mask-card-#{other_mask.id}")
    refute has_element?(view, "#mask-card-#{demo_mask.id}")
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

  test "toggles visibility for any stored character", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 45_100, name: "Foreign Vis"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = render_click(view, "toggle-ship-visibility", %{"id" => other.id})

    refute Accounts.get_character(other.id).ship_on_chain
    assert html =~ "Show Foreign Vis&#39;s ship on chain"
  end

  test "a new mask map starts with a Jita node holding the welcome notes", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.create_mask(%{name: "Fresh Corp", kind: "corporation"})
    {:ok, _} = Masks.add_membership(mask, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{mask.id}"]|)
    |> render_click()

    [map] = Mapping.list_maps_for_mask(mask.id)
    jita = Enum.find(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))

    assert jita
    assert [%{body: shortcuts}, %{body: markdown}] = Mapping.list_comments(jita.id)
    assert shortcuts =~ "# Shortcuts"
    assert markdown =~ "**Bold**"
  end

  test "switching to a mask with an empty map seeds the Jita notes", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.create_mask(%{name: "Old Corp", kind: "corporation"})
    {:ok, _} = Masks.add_membership(mask, character)
    {:ok, map} = Mapping.create_map(%{name: "Home", mask_id: mask.id})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{mask.id}"]|)
    |> render_click()

    jita = Enum.find(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))

    assert jita
    assert [%{body: shortcuts}, %{body: markdown}] = Mapping.list_comments(jita.id)
    assert shortcuts =~ "# Shortcuts"
    assert markdown =~ "**Bold**"
  end

  test "removing the last character of a corporation prunes its mask", %{
    conn: conn,
    character: character
  } do
    {:ok, character} =
      Accounts.update_character(character, %{
        corporation_id: 98_000_045,
        corporation_name: "Staying Corp"
      })

    {:ok, other} =
      Accounts.upsert_character(%{
        eve_id: 43_500,
        name: "Corp Pilot",
        corporation_id: 98_000_044,
        corporation_name: "Leaving Corp"
      })

    {:ok, corp_mask} = Masks.ensure_corporation_mask(other)

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{corp_mask.id}"]|)
    |> render_click()

    assert view |> element("#topbar-mask") |> render() =~ "Leaving Corp"

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element(~s|#character-card-#{other.id} button[title="Remove Corp Pilot"]|)
    |> render_click()

    refute has_element?(
             view,
             ~s|button[phx-click="switch-mask"][phx-value-id="#{corp_mask.id}"]|
           )

    assert view |> element("#topbar-mask") |> render() =~ "Private"
    refute Enum.any?(Masks.list_masks(), &(&1.id == corp_mask.id))
    assert Mapping.list_maps_for_mask(corp_mask.id) == []
  end

  test "the personal mask is shared by every character", %{conn: conn, character: character} do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 44_100, name: "Other Pilot"})

    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, same} = Masks.ensure_personal_mask(other)

    assert personal.id == same.id
    assert personal.name == "Private"

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert view |> element("#topbar-mask") |> render() =~ "Private"
  end

  test "account tab shows personal stat sections", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    refute html =~ ~s(phx-value-tab="statistics")
    assert html =~ "Statistics"
    assert html =~ "Signatures"
    assert html =~ "Wormholes"
    assert html =~ "Comments"
    assert html =~ "Systems visited"
    assert html =~ "Logins"
    assert html =~ "Last login"
  end

  test "account tab sums statistics across the account's characters", %{
    conn: conn,
    character: character
  } do
    {:ok, other} =
      Accounts.upsert_character(%{
        eve_id: 42_900,
        name: "Stats Alt",
        owner_hash: "stats-account"
      })

    {:ok, character} = Accounts.update_character(character, %{owner_hash: "stats-account"})
    Accounts.bump_stats(character, signatures_added: 1_234, login_count: 11)
    Accounts.bump_stats(other, signatures_added: 4_321, systems_visited: 2_000, login_count: 22)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~ ~r/<dt class="opacity-70">Added<\/dt>\s*<dd>5,555<\/dd>/
    assert html =~ ~r/<dt class="opacity-70">Systems visited<\/dt>\s*<dd>2,000<\/dd>/
    assert html =~ ~r/<dt class="opacity-70">Logins<\/dt>\s*<dd>33<\/dd>/
  end

  test "flash toasts render below the topbar and auto-dismiss", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html =
      view
      |> element(~s|nav form[phx-submit="system-search-submit"]|)
      |> render_submit(%{search: "nope"})

    assert html =~ "mt-12"
    assert html =~ "mr-3"
    assert html =~ "AutoDismiss"
    assert html =~ "data-timeout=\"4000\""
    refute html =~ "stale-toast"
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

  test "only one character dot is tracked and the topbar name follows it", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_001, name: "Other Char"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}'] .avatar-online"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{other.id}'] .avatar-offline"
           )

    assert has_element?(view, "#topbar .dropdown-start div[role='button']", character.name)

    view
    |> element("#topbar button[phx-click='toggle-character-tracked'][phx-value-id='#{other.id}']")
    |> render_click()

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{other.id}'] .avatar-online"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}'] .avatar-offline"
           )

    assert has_element?(view, "#topbar .dropdown-start div[role='button']", "Other Char")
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

    view |> element("#settings-button") |> render_click()
    settings_html = view |> element("#settings-widget") |> render()
    assert settings_html =~ "add-character"
  end

  test "account tab manages characters and masks", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      {:ok, view, _html} = live(conn, ~p"/dashboard")

      view |> element("#settings-button") |> render_click()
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

  test "account tab hides mask management from non-admins", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~ "remove-character"
    refute html =~ "toggle-new-mask"
    refute html =~ "delete-mask"

    html = render_click(view, "create-mask", %{"name" => "Sneaky Mask", "corporation_id" => ""})

    assert html =~ "Admin access required"
    refute Enum.any?(Masks.list_masks(), &(&1.name == "Sneaky Mask"))
  end

  test "account cards show every character's ship and location and switch on selection", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_100, name: "lostcoastwizard"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    send(view.pid, {
      :topbar_loaded,
      %{
        tq_online: true,
        tq_players: 1000,
        current_system_name: "Jita",
        character_online: true,
        ship_type_id: 587,
        presences: %{
          character.eve_id => %{
            system_name: "Jita",
            online: true,
            ship_name: "Rifter",
            ship_type_id: 587
          },
          other.eve_id => %{
            system_name: "J231710",
            online: false,
            ship_name: "/",
            ship_type_id: 81_047,
            ship_type_name: "Torrent"
          }
        },
        now: DateTime.utc_now()
      }
    })

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    current_card = view |> element("#character-card-#{character.id}") |> render()
    other_card = view |> element("#character-card-#{other.id}") |> render()

    assert current_card =~ "Rifter · Jita"
    assert current_card =~ "https://images.evetech.net/types/587/render?size=64"
    assert current_card =~ "avatar avatar-online"
    assert current_card =~ "border-success"
    assert current_card =~ "Online"
    refute current_card =~ "Current"

    assert other_card =~ "Torrent · J231710"
    assert other_card =~ "https://images.evetech.net/types/81047/render?size=64"
    assert other_card =~ ~s(class="size-8 object-contain")
    assert other_card =~ "Offline"
    assert other_card =~ "avatar avatar-offline"
    refute other_card =~ "border-success"

    assert other_card =~
             ~s(phx-click="toggle-character-tracked")

    assert other_card =~ ~s(phx-value-id="#{other.id}")
  end

  test "account character cards keep session order and expose keyboard navigation", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_200, name: "Second Char"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => other.eve_id, "name" => other.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    {first, _} = :binary.match(html, "character-card-#{character.id}")
    {second, _} = :binary.match(html, "character-card-#{other.id}")

    assert first < second
    assert html =~ ~s(phx-hook="CardGrid")
    assert html =~ "data-card-grid"

    assert view |> element("#character-card-#{other.id}") |> render() =~
             ~s(role="button")

    assert has_element?(view, "#character-card-#{other.id}[data-card][tabindex='0']")
    assert has_element?(view, "#character-card-#{character.id}[data-card][tabindex='-1']")
    assert has_element?(view, "#character-card-#{other.id}[aria-current='true']")
    refute has_element?(view, "#character-card-#{character.id}[aria-current='true']")
  end

  test "toggling tracking from the account tab keeps settings open", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_400, name: "Live Switch"})

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    assert has_element?(view, "#settings-widget")
    assert has_element?(view, "#character-card-#{other.id}.border-success")
    refute has_element?(view, "#character-card-#{character.id}.border-success")
    assert Accounts.get_character(other.id).tracked
    refute Accounts.get_character(character.id).tracked
  end

  test "the selected mask survives a reload", %{conn: conn, character: character} do
    {:ok, mask} = Masks.create_mask(%{name: "Persisted Corp", kind: "corporation"})
    {:ok, _} = Masks.add_membership(mask, character)

    session =
      Plug.Test.init_test_session(conn, %{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "mask_id" => mask.id
      })

    {:ok, view, _html} = live(session, ~p"/dashboard")

    assert view |> element("#topbar-mask") |> render() =~ "Persisted Corp"
    assert [map] = Mapping.list_maps_for_mask(mask.id)
    assert Enum.any?(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))
  end

  test "switching masks stores the choice in the session", %{
    conn: conn,
    character: character
  } do
    {:ok, mask} = Masks.create_mask(%{name: "Remember Me", kind: "corporation"})
    {:ok, _} = Masks.add_membership(mask, character)
    mask_id = mask.id

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view
    |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{mask.id}"]|)
    |> render_click()

    assert view |> element("#topbar-mask") |> render() =~ "Remember Me"
    assert_push_event(view, "mask-switched", %{mask_id: ^mask_id})
  end

  test "mask cards switch the active mask when selected", %{conn: conn, character: character} do
    {:ok, personal} = Masks.ensure_personal_mask(character)

    {:ok, other_mask} =
      Masks.create_mask(%{
        name: "Corp Ops",
        kind: "corporation",
        owner_character_id: character.id
      })

    {:ok, _} = Masks.add_membership(other_mask, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert has_element?(view, "#mask-card-#{personal.id}.border-success")
    assert has_element?(view, "#mask-card-#{personal.id} .avatar-online")
    refute has_element?(view, "#mask-card-#{other_mask.id}.border-success")

    view
    |> element("#mask-card-#{other_mask.id} button[phx-click='switch-mask']")
    |> render_click()

    assert has_element?(view, "#mask-card-#{other_mask.id}.border-success")
    assert has_element?(view, "#mask-card-#{other_mask.id} .avatar-online")
    refute has_element?(view, "#mask-card-#{personal.id}.border-success")
    refute has_element?(view, "#mask-card-#{personal.id} .avatar-online")
  end

  test "mask cards show corporation logos and a placeholder for the personal mask", %{
    conn: conn,
    character: character
  } do
    {:ok, personal} = Masks.ensure_personal_mask(character)

    {:ok, corp} =
      Masks.create_mask(%{
        name: "Corp Ops",
        kind: "corporation",
        eve_owner_id: 98_000_002
      })

    {:ok, _} = Masks.add_membership(corp, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert view |> element("#mask-card-#{corp.id}") |> render() =~
             "https://images.evetech.net/corporations/98000002/logo?size=64"

    assert view |> element("#mask-card-#{personal.id}") |> render() =~
             "/images/alliance-default.png"
  end

  test "removing the current character from the account tab navigates away", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#settings-button") |> render_click()
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert {_, {:live_redirect, %{to: "/dashboard"}}} =
             view
             |> element(
               ~s|#character-card-#{character.id} button[title="Remove #{character.name}"]|
             )
             |> render_click()
  end

  test "switching characters updates the session", %{conn: conn, character: character} do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 44_000, name: "Switch Target"})

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id, other.eve_id]
      })
      |> switch_session(other.eve_id)

    assert conn.status == 204
    assert %{"id" => id, "name" => _} = get_session(conn, "current_user")
    assert id == other.eve_id
    assert other.eve_id in get_session(conn, "character_ids")

    denied =
      build_conn()
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => character.eve_id, "name" => character.name},
        "character_ids" => [character.eve_id]
      })
      |> switch_session(999_999)

    assert denied.status == 404
    assert get_session(denied, "current_user")["id"] == character.eve_id
  end

  defp switch_session(conn, eve_id) do
    conn =
      conn
      |> put_private(:plug_skip_csrf_protection, false)
      |> get("/")

    Plug.CSRFProtection.load_state(conn.secret_key_base, get_session(conn, "_csrf_token"))
    token = Plug.CSRFProtection.get_csrf_token()

    post(conn, "/auth/session/#{eve_id}", %{"_csrf_token" => token})
  end
end
