defmodule ZtripwireWeb.DashboardLiveTest do
  use ZtripwireWeb.DashboardCase, async: false

  alias Ztripwire.TestEnv

  test "logged in characters get their own map instead of the demo map", %{
    conn: conn,
    character: character
  } do
    {:ok, _view, html} = live(login(conn, character), ~p"/dashboard")

    refute html =~ "Demo mode"
    refute html =~ "Demo User"
    refute html =~ "J150321"
    assert html =~ character.name

    {:ok, mask} = Masks.ensure_personal_mask(character)
    assert Mapping.list_systems(mask.id) == []
  end

  test "switching to an empty mask clears the selected system from the path", %{
    conn: conn,
    character: character
  } do
    {_mask, _map, _system} = setup_with_system(%{character: character}, "J150321")
    {:ok, public} = Masks.ensure_public_mask()

    {:ok, view, _html} = live(login(conn, character), ~p"/J150321")

    render_click(view, "switch-mask", %{"id" => to_string(public.id)})

    assert_patch(view, "/dashboard")
    refute render(view) =~ "J150321"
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
    assert view |> element("#claim-admin-modal") |> render() =~ "overlay-panel-modal"
    assert has_element?(view, "#claim-admin-banner")
  end

  test "deferring the admin prompt keeps the banner", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    view |> element("#claim-admin-modal button", "Later") |> render_click()

    refute has_element?(view, "#claim-admin-modal")
    assert has_element?(view, "#claim-admin-banner")
    refute Accounts.get_character(character.id).is_admin
  end

  test "a wrong client secret keeps the admin prompt", %{conn: conn, character: character} do
    TestEnv.put_env("EVESSO_CLIENT_SECRET", "claim-secret")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html =
      view
      |> element("#claim-admin-form")
      |> render_submit(%{"code" => "wrong"})

    assert html =~ "That client secret is not valid"
    assert has_element?(view, "#claim-admin-modal")
    refute Accounts.get_character(character.id).is_admin
  end

  test "claiming admin promotes the character and unlocks mask administration", %{
    conn: conn,
    character: character
  } do
    TestEnv.put_env("EVESSO_CLIENT_SECRET", "claim-secret")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html =
      view
      |> element("#claim-admin-form")
      |> render_submit(%{"code" => "claim-secret"})

    assert html =~ "You are now an admin"
    refute has_element?(view, "#claim-admin-modal")
    refute has_element?(view, "#claim-admin-banner")
    assert Accounts.get_character(character.id).is_admin

    open_settings(view)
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
    TestEnv.put_env("EVESSO_CLIENT_SECRET", "claim-secret")

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    {:ok, _faster} = Accounts.upsert_character(%{eve_id: 43_000, name: "Faster", is_admin: true})

    view |> element("#claim-admin-banner button") |> render_click()

    html =
      view
      |> element("#claim-admin-form")
      |> render_submit(%{"code" => "claim-secret"})

    assert html =~ "An admin already exists"
    refute Accounts.get_character(character.id).is_admin
  end

  test "another character on the same account keeps the admin settings", %{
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
        owner_hash: "shared-account"
      })

    {:ok, view, _html} = live(login(conn, alt), ~p"/dashboard")

    open_settings(view)
    html = render_click(view, "settings-tab", %{"tab" => "admin"})

    assert html =~ "Mask administration"
  end

  test "another character on a different account does not inherit admin", %{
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
        eve_id: 43_101,
        name: "Foreign Alt",
        owner_hash: "other-account"
      })

    {:ok, view, _html} = live(login(conn, alt), ~p"/dashboard")

    open_settings(view)
    html = render_click(view, "settings-tab", %{"tab" => "admin"})

    refute html =~ "Mask administration"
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

  test "the topbar player count links to eve-offline", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    topbar = view |> element("#topbar-tq") |> render()
    assert topbar =~ ~s|href="https://eve-offline.net/?server=tranquility"|
    assert topbar =~ ~s|target="_blank"|
    assert topbar =~ ~s|rel="noopener noreferrer"|
  end
end
