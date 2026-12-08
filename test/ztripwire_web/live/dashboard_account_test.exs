defmodule ZtripwireWeb.Dashboard.AccountTest do
  use ZtripwireWeb.DashboardCase, async: false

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

  test "account card outlines toggle tracking independently per character", %{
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert has_element?(view, "#character-card-#{character.id}[aria-pressed='true']")
    assert has_element?(view, "#character-card-#{other.id}[aria-pressed='true']")
    assert has_element?(view, "#character-card-#{character.id}.border-success")
    assert has_element?(view, "#character-card-#{other.id}.border-success")
    assert Ztripwire.Tracking.Presence.viewers(character.eve_id) > 0
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) > 0

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    refute Accounts.get_character(other.id).tracked
    assert Accounts.get_character(character.id).tracked
    assert Ztripwire.Tracking.tracking?(other)
    assert Ztripwire.Tracking.tracking?(character)
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) == 0
    assert Ztripwire.Tracking.Presence.viewers(character.eve_id) > 0
    refute has_element?(view, "#character-card-#{other.id}.border-success")
    assert has_element?(view, "#character-card-#{character.id}.border-success")

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    assert Accounts.get_character(other.id).tracked
    assert Ztripwire.Tracking.tracking?(other)
    assert Ztripwire.Tracking.Presence.viewers(other.eve_id) > 0
    assert has_element?(view, "#character-card-#{other.id}.border-success")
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

      open_settings(view)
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

  test "restores only session account characters when the session names one", %{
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

    {:ok, _foreign} =
      Accounts.upsert_character(%{
        eve_id: 43_060,
        name: "Foreign Char",
        owner_hash: "foreign-account"
      })

    {:ok, view, html} = live(login(conn, main), ~p"/dashboard")

    assert html =~ "Account Alt"
    refute html =~ "Foreign Char"

    assert has_element?(
             view,
             "nav button[phx-click='toggle-character-tracked'][phx-value-id='#{alt.id}']"
           )

    open_settings(view)
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~ "Account Alt"
    refute html =~ "Foreign Char"
  end

  test "removing an unknown character is rejected", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = render_click(view, "remove-character", %{"id" => 999_999})

    assert html =~ "Character not found"
    assert Accounts.get_character(character.id) != nil
  end

  test "removing a character keeps all corporation masks", %{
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element(~s|#character-card-#{other.id} button[title="Remove Corp Mate"]|)
    |> render_click()

    assert Accounts.get_character(other.id) == nil
    assert Masks.get_mask(leaving_mask.id) != nil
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

    open_settings(view)
    refute has_element?(view, "#mask-card-#{other_mask.id}")
    refute has_element?(view, "#mask-card-#{demo_mask.id}")
  end

  test "rejects visibility toggles for characters outside the session", %{
    conn: conn,
    character: character
  } do
    {:ok, other} = Accounts.upsert_character(%{eve_id: 45_100, name: "Foreign Vis"})

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    html = render_click(view, "toggle-ship-visibility", %{"id" => other.id})

    assert Accounts.get_character(other.id).ship_on_chain
    assert html =~ "Character not found"
  end

  test "switching to a mask creates an empty Home map", %{
    conn: conn,
    character: character
  } do
    {:ok, empty_mask} = Masks.create_mask(%{name: "Old Corp", kind: "corporation"})
    {:ok, _} = Masks.add_membership(empty_mask, character)
    {:ok, _existing} = Mapping.create_map(%{name: "Home", mask_id: empty_mask.id})

    {:ok, fresh_mask} = Masks.create_mask(%{name: "Fresh Corp", kind: "corporation"})
    {:ok, _} = Masks.add_membership(fresh_mask, character)

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    for mask <- [fresh_mask, empty_mask] do
      view
      |> element(~s|button[phx-click="switch-mask"][phx-value-id="#{mask.id}"]|)
      |> render_click()

      assert [map] = Mapping.list_maps_for_mask(mask.id)
      assert map.name == "Home"
      assert Mapping.list_systems(map.mask_id) == []
    end
  end

  test "removing the last character of a corporation keeps its mask", %{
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element(~s|#character-card-#{other.id} button[title="Remove Corp Pilot"]|)
    |> render_click()

    refute has_element?(
             view,
             ~s|button[phx-click="switch-mask"][phx-value-id="#{corp_mask.id}"]|
           )

    assert view |> element("#topbar-mask") |> render() =~ "Private"
    assert Enum.any?(Masks.list_masks(), &(&1.id == corp_mask.id))
    assert Mapping.list_maps_for_mask(corp_mask.id) != []
  end

  test "the personal mask is scoped to the account", %{conn: conn, character: character} do
    {:ok, sibling} =
      Accounts.upsert_character(%{
        eve_id: 44_100,
        name: "Sibling Pilot",
        owner_hash: "shared-account"
      })

    {:ok, sibling_two} =
      Accounts.upsert_character(%{
        eve_id: 44_101,
        name: "Sibling Two",
        owner_hash: "shared-account"
      })

    {:ok, other} = Accounts.upsert_character(%{eve_id: 44_102, name: "Other Pilot"})

    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, same} = Masks.ensure_personal_mask(sibling)
    {:ok, same_two} = Masks.ensure_personal_mask(sibling_two)
    {:ok, foreign} = Masks.ensure_personal_mask(other)

    assert same.id == same_two.id
    refute personal.id == same.id
    refute personal.id == foreign.id
    refute same.id == foreign.id
    assert personal.name == "Private"

    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    assert view |> element("#topbar-mask") |> render() =~ "Private"
  end

  test "account tab shows personal stat sections", %{conn: conn, character: character} do
    {:ok, view, _html} = live(login(conn, character), ~p"/dashboard")

    open_settings(view)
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

    open_settings(view)
    html = render_click(view, "settings-tab", %{"tab" => "account"})

    assert html =~
             ~r/<dt class="whitespace-nowrap opacity-70">Added<\/dt>\s*<dd class="whitespace-nowrap">5,555<\/dd>/

    assert html =~
             ~r/<dt class="whitespace-nowrap opacity-70">Systems visited<\/dt>\s*<dd class="whitespace-nowrap">2,000<\/dd>/

    assert html =~
             ~r/<dt class="whitespace-nowrap opacity-70">Logins<\/dt>\s*<dd class="whitespace-nowrap">33<\/dd>/
  end

  test "topbar dots follow per-character tracking and the name follows the session character", %{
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
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{other.id}'] .avatar-online"
           )

    assert has_element?(view, "#topbar .dropdown-start button", character.name)

    view
    |> element("#topbar button[phx-click='toggle-character-tracked'][phx-value-id='#{other.id}']")
    |> render_click()

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{other.id}'] .avatar-offline"
           )

    assert has_element?(
             view,
             "#topbar button[phx-click='toggle-character-visibility'][phx-value-id='#{character.id}'] .avatar-online"
           )

    assert has_element?(view, "#topbar .dropdown-start button", character.name)
  end

  test "account cards show every character's ship and location", %{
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
      character.eve_id,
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

    open_settings(view)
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
    assert other_card =~ "avatar avatar-online"
    assert other_card =~ "border-success"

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

    open_settings(view)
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    view
    |> element("#character-card-#{other.id} button[phx-click='toggle-character-tracked']")
    |> render_click()

    assert has_element?(view, "#settings-widget")
    refute has_element?(view, "#character-card-#{other.id}.border-success")
    assert has_element?(view, "#character-card-#{character.id}.border-success")
    refute Accounts.get_character(other.id).tracked
    assert Accounts.get_character(character.id).tracked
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
    assert Mapping.list_systems(map.mask_id) == []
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

    open_settings(view)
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

    open_settings(view)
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

    open_settings(view)
    render_click(view, "settings-tab", %{"tab" => "account"})

    assert {_, {:live_redirect, %{to: "/dashboard"}}} =
             view
             |> element(
               ~s|#character-card-#{character.id} button[title="Remove #{character.name}"]|
             )
             |> render_click()
  end
end
