defmodule ZtripwireWeb.Dashboard.DemoSyncTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "demo mode explains missing SSO configuration", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/dashboard")

    assert html =~ "Demo mode"
    assert html =~ "EVESSO_CLIENT_ID"
    refute html =~ "/auth/evesso"
    refute html =~ ~s|phx-click="add-character"|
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
    on_exit(fn -> Gates.clear() end)

    {:ok, view, _html} = live(conn, ~p"/dashboard")
    view |> element("#show-favorite") |> render_click()

    assert render(view) =~ "Gate routes need the SDE gate data"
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
