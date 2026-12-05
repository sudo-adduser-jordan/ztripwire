defmodule ZtripwireWeb.Dashboard.AdminTest do
  use ZtripwireWeb.DashboardCase, async: false

  test "non-admins cannot open the admin settings tab", %{conn: conn, character: character} do
    {:ok, view, _html} = conn |> login(character) |> live(~p"/dashboard")

    refute Accounts.admin?(character)

    html = render_click(view, "open-settings", %{"tab" => "admin"})

    assert has_element?(view, "#settings-widget")
    assert html =~ "Admin access required"
    refute html =~ "Add corporation"
    refute html =~ "Mask administration"

    html = render_click(view, "settings-tab", %{"tab" => "admin"})
    assert html =~ "Admin access required"

    html = render_click(view, "set-branding", %{"corporation_id" => ""})
    assert html =~ "Admin access required"
  end

  test "admin tab shows the metrics link when dev routes are enabled", %{conn: conn} do
    previous = Application.get_env(:ztripwire, :dev_routes)
    Application.put_env(:ztripwire, :dev_routes, true)

    try do
      {:ok, view, _html} = live(conn, ~p"/dashboard")

      open_settings(view)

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

    open_settings(view)

    refute render(view) =~ ~s|href="/dev/dashboard"|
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "admin"})

    assert has_element?(view, "#branding-form option[value='98000312']", "Alt Branding Corp")

    html = view |> element("#branding-form") |> render_change(%{"corporation_id" => "98000312"})

    assert html =~ "Branding set to Alt Branding Corp"
    assert page_title(view) == "Alt Branding Corp"
    assert Accounts.branding().corporation_id == 98_000_312

    assert_push_event(view, "set-favicon", %{
      href: "https://images.evetech.net/corporations/98000312/logo?size=64"
    })

    html = view |> element("#branding-form") |> render_change(%{"corporation_id" => ""})

    assert html =~ "Branding reset to zTripwire"
    assert page_title(view) == "zTripwire"
    assert_push_event(view, "set-favicon", %{href: "/images/logo.svg"})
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

    open_settings(view)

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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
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

  test "admin creates members-only and corporation masks from the account tab", %{
    conn: conn,
    character: character
  } do
    {:ok, admin} = Accounts.upsert_character(%{eve_id: character.eve_id, is_admin: true})

    {:ok, view, _html} = live(login(conn, admin), ~p"/dashboard")

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    current_mask = view |> element("#topbar-mask") |> render()

    view |> element("button[phx-click='toggle-new-mask']") |> render_click()

    html =
      view
      |> element("#new-mask-form")
      |> render_submit(%{"name" => "Members Ops", "corporation_id" => ""})

    assert html =~ "Created Members Ops"
    assert view |> element("#topbar-mask") |> render() == current_mask

    members = Enum.find(Masks.list_masks(), &(&1.name == "Members Ops"))
    assert members.kind == "custom"
    assert Masks.member?(members, admin)
    assert has_element?(view, "#mask-card-#{members.id}")

    view |> element("button[phx-click='toggle-new-mask']") |> render_click()

    html =
      view
      |> element("#new-mask-form")
      |> render_submit(%{"name" => "Corp Ops", "corporation_id" => "98500200"})

    assert html =~ "Created Corp Ops"

    corporation = Enum.find(Masks.list_masks(), &(&1.name == "Corp Ops"))
    assert corporation.kind == "corporation"
    assert corporation.eve_owner_id == 98_500_200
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

    open_settings(view)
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert has_element?(view, "#mask-card-#{public.id}")
    assert has_element?(view, "#mask-card-#{public.id} .badge-warning")

    render_click(view, "delete-mask", %{"id" => public.id})

    assert Masks.get_mask(public.id) == nil
    refute has_element?(view, "#mask-card-#{public.id}")
  end

  test "account tab hides mask management from non-admins", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~ "remove-character"
    refute html =~ "toggle-new-mask"
    refute html =~ "delete-mask"

    html = render_click(view, "create-mask", %{"name" => "Sneaky Mask", "corporation_id" => ""})

    assert html =~ "Admin access required"
    refute Enum.any?(Masks.list_masks(), &(&1.name == "Sneaky Mask"))
  end
end
