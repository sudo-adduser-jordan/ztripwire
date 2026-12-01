defmodule ZtripwireWeb.Dashboard.DemoSettingsTest do
  use ZtripwireWeb.DemoCase, async: true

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

    html = render(view)
    assert html =~ "Theme"
    assert html =~ "←"

    view
    |> render_keydown("toggle-settings", %{"key" => "Escape"})

    refute has_element?(view, "#settings-widget")
    assert render(view) =~ "→"

    view
    |> render_keydown("toggle-settings", %{"key" => "Escape"})

    assert has_element?(view, "#settings-widget")
    assert render(view) =~ "←"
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

  test "theme settings list core and common themes in separate sections", %{
    conn: conn
  } do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    for mode <- ~w(system light dark) do
      refute has_element?(view, "button[data-phx-mode='#{mode}']")
    end

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})

    core = view |> element("#theme-container-core") |> render()
    common = view |> element("#theme-container-common") |> render()
    pirate = view |> element("#theme-container-pirate") |> render()

    common_themes =
      ~w(nord dracula gruvbox tokyo-night catppuccin one-dark solarized-dark everforest)

    for theme <- ~w(phoenix carbon eve-online) do
      assert core =~ ~s|id="theme-button-#{theme}"|
    end

    for theme <- common_themes do
      assert common =~ ~s|id="theme-button-#{theme}"|
      refute core =~ ~s|id="theme-button-#{theme}"|
      refute pirate =~ ~s|id="theme-button-#{theme}"|
    end

    assert length(Regex.scan(~r/data-theme-swatch/, core)) == 4 * 3
    assert length(Regex.scan(~r/data-theme-swatch/, common)) == 4 * 8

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

    html = render(view)
    assert html =~ "Admin"
    assert html =~ "Mask administration"
  end

  test "demo dropdowns dot the tracked characters and mask green", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/dashboard")

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='1'] .avatar-online"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='2'] .avatar-online"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='3'] .avatar-online"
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
end
