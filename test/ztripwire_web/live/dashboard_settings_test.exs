defmodule ZtripwireWeb.Dashboard.SettingsTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "settings are per character", %{conn: conn, character: character} do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "widgets"})
    view |> element("#toggle-widget-notes") |> render_click()

    refute has_element?(view, "#notes")
    refute Settings.get(character).widget_notes

    {:ok, other} = Accounts.upsert_character(%{eve_id: 43_100, name: "Alt Character"})
    assert Settings.get(other).widget_notes

    {:ok, other_view, _html} = live(login(conn, other), ~p"/dashboard")

    assert has_element?(other_view, "#notes")

    open_settings(other_view)
    render_click(other_view, "settings-tab", %{"tab" => "widgets"})
    assert has_element?(other_view, "#toggle-widget-notes[checked]")
  end

  test "layouts settings tab lists core layouts without remove controls", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

  test "a custom background image replaces the EVE hero and turns the video off", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#page-background[data-custom-image='false']")
    assert has_element?(view, "#page-background[data-video='true']")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})

    view
    |> element("#background-image-form")
    |> render_change(%{background: "https://cdn.test/background.jpg"})

    assert has_element?(view, "#page-background[data-custom-image='true']")
    assert has_element?(view, "#page-background[data-video='false']")
    assert has_element?(view, "#toggle-background-video[disabled]")

    assert view |> element("#page-background img") |> render() =~
             "https://cdn.test/background.jpg"

    assert Settings.get(character).background_image == "https://cdn.test/background.jpg"
    refute Settings.get(character).show_background_video
  end

  test "the image toggle hides the custom background image", %{conn: conn, character: character} do
    {:ok, _} = Settings.update(character, %{background_image: "https://cdn.test/background.jpg"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#page-background img")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})
    view |> element("#toggle-background-image") |> render_click()

    refute has_element?(view, "#page-background img")
    assert has_element?(view, "#page-background[data-image='false']")
    refute Settings.get(character).show_background_image
  end

  test "the video toggle hides the EVE background video", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert has_element?(view, "#page-background[data-video='true']")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})
    view |> element("#toggle-background-video") |> render_click()

    assert has_element?(view, "#page-background[data-video='false']")
    refute Settings.get(character).show_background_video
  end

  test "turning both background toggles off hides the EVE hero", %{
    conn: conn,
    character: character
  } do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "themes"})
    view |> element("#toggle-background-image") |> render_click()
    view |> element("#toggle-background-video") |> render_click()

    assert has_element?(view, "#page-background[data-image='false'][data-video='false']")
    refute Settings.get(character).show_background_image
    refute Settings.get(character).show_background_video
  end
end
