defmodule Ztripwire.AccountsTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.Accounts

  @valid_attrs %{
    eve_id: 1234,
    name: "Kariyo Astrien",
    refresh_token: "secret-refresh-token",
    scopes: ["esi-location.read_location.v1"]
  }

  test "upsert_character/1 inserts a new character" do
    assert {:ok, character} = Accounts.upsert_character(@valid_attrs)
    assert character.eve_id == 1234
    assert character.name == "Kariyo Astrien"
    assert character.scopes == ["esi-location.read_location.v1"]
  end

  test "refresh_token is encrypted at rest but transparently decrypted on load" do
    {:ok, _} = Accounts.upsert_character(@valid_attrs)

    %{rows: [[stored]]} =
      Repo.query!("SELECT refresh_token FROM characters WHERE eve_id = 1234")

    refute stored == "secret-refresh-token"
    assert character = Accounts.get_character_by_eve_id(1234)
    assert character.refresh_token == "secret-refresh-token"
  end

  test "upsert_character/1 updates an existing character instead of duplicating" do
    {:ok, original} = Accounts.upsert_character(@valid_attrs)

    {:ok, updated} =
      Accounts.upsert_character(
        Map.merge(@valid_attrs, %{
          name: "Renamed Character",
          last_login_at: DateTime.utc_now() |> DateTime.truncate(:second)
        })
      )

    assert updated.id == original.id
    assert updated.name == "Renamed Character"
    assert length(Accounts.list_characters()) == 1
  end

  test "upsert_character/1 defaults is_admin to false and persists grants" do
    assert {:ok, character} = Accounts.upsert_character(@valid_attrs)
    refute character.is_admin

    assert {:ok, updated} = Accounts.upsert_character(%{eve_id: 1234, is_admin: true})
    assert updated.id == character.id
    assert updated.is_admin
  end

  test "update_character/2 toggles visibility and tracking flags" do
    {:ok, character} = Accounts.upsert_character(@valid_attrs)
    assert character.ship_on_chain
    assert character.character_on_chain
    assert character.tracked

    assert {:ok, hidden} = Accounts.update_character(character, %{ship_on_chain: false})
    refute hidden.ship_on_chain
    assert hidden.character_on_chain

    assert %{ship_on_chain: false, character_on_chain: true} =
             Accounts.get_character(character.id)

    assert {:ok, untracked} = Accounts.update_character(hidden, %{tracked: false})
    refute untracked.tracked

    assert {:ok, visible} =
             Accounts.update_character(untracked, %{
               ship_on_chain: true,
               character_on_chain: true,
               tracked: true
             })

    assert visible.ship_on_chain
    assert visible.character_on_chain
    assert visible.tracked
  end

  test "bump_stats/2 increments counters" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 4321, name: "Counter"})

    assert {1, nil} = Accounts.bump_stats(character.id, login_count: 1, systems_visited: 2)
    assert {1, nil} = Accounts.bump_stats(character, login_count: 1)
    assert {0, nil} = Accounts.bump_stats(character.id, login_count: 0)

    reloaded = Accounts.get_character(character.id)
    assert reloaded.login_count == 2
    assert reloaded.systems_visited == 2
  end

  test "attrs_from_ueberauth/1 builds attributes from an auth struct" do
    auth = %Ueberauth.Auth{
      uid: 9876,
      info: %Ueberauth.Auth.Info{name: "Daimian Mercer"},
      credentials: %Ueberauth.Auth.Credentials{
        refresh_token: "rt",
        scopes: ["scope-a"]
      }
    }

    attrs = Accounts.attrs_from_ueberauth(auth)

    assert attrs.eve_id == 9876
    assert attrs.name == "Daimian Mercer"
    assert attrs.refresh_token == "rt"
    assert attrs.scopes == ["scope-a"]
    assert is_nil(attrs.owner_hash)
  end

  test "attrs_from_ueberauth/1 carries the owner hash" do
    auth = %Ueberauth.Auth{
      uid: 9877,
      info: %Ueberauth.Auth.Info{name: "Owned Character"},
      credentials: %Ueberauth.Auth.Credentials{refresh_token: "rt"},
      extra: %Ueberauth.Auth.Extra{raw_info: %{user: %{owner_hash: "owner-hash"}}}
    }

    assert Accounts.attrs_from_ueberauth(auth).owner_hash == "owner-hash"
  end

  test "owner_changed?/2 detects a transferred character" do
    {:ok, character} =
      Accounts.upsert_character(%{eve_id: 8100, name: "Owned", owner_hash: "hash-1"})

    assert Accounts.owner_changed?(character, %{character | owner_hash: "hash-2"})
    refute Accounts.owner_changed?(character, %{character | owner_hash: "hash-1"})

    refute Accounts.owner_changed?(%{character | owner_hash: nil}, %{
             character
             | owner_hash: "hash-2"
           })

    refute Accounts.owner_changed?(nil, character)
  end

  test "list_account_characters/1 returns only characters sharing the owner hash" do
    {:ok, main} =
      Accounts.upsert_character(%{eve_id: 8401, name: "Main", owner_hash: "account-4"})

    {:ok, _alt} =
      Accounts.upsert_character(%{eve_id: 8402, name: "Alt", owner_hash: "account-4"})

    {:ok, other} =
      Accounts.upsert_character(%{eve_id: 8403, name: "Other", owner_hash: "account-5"})

    assert Enum.map(Accounts.list_account_characters(main), & &1.eve_id) == [8401, 8402]

    assert Enum.map(Accounts.list_account_characters(other), & &1.eve_id) == [8403]
  end

  test "list_account_characters/1 returns only the character without an owner hash" do
    {:ok, first} = Accounts.upsert_character(%{eve_id: 8501, name: "First"})
    {:ok, second} = Accounts.upsert_character(%{eve_id: 8502, name: "Second"})

    assert Enum.map(Accounts.list_account_characters(first), & &1.eve_id) == [8501]

    assert Enum.map(Accounts.list_account_characters(second), & &1.eve_id) == [8502]
  end

  test "first login creates a user tied to the character" do
    {:ok, main} = Accounts.upsert_character(%{eve_id: 8701, name: "Main"})

    assert is_integer(main.user_id)
    assert %{id: user_id} = Accounts.get_user(main.user_id)
    assert user_id == main.user_id
    assert Enum.map(Accounts.list_account_characters(main), & &1.eve_id) == [8701]
  end

  test "any character added to the user can access the user" do
    {:ok, main} = Accounts.upsert_character(%{eve_id: 8711, name: "Main"})

    {:ok, alt} = Accounts.login_character(%{eve_id: 8712, name: "Alt"}, main)

    assert alt.user_id == main.user_id
    assert Enum.map(Accounts.list_account_characters(main), & &1.eve_id) == [8711, 8712]
    assert Enum.map(Accounts.list_account_characters(alt), & &1.eve_id) == [8711, 8712]

    reloaded = Accounts.get_character_by_eve_id(8712)
    assert Enum.map(Accounts.list_account_characters(reloaded), & &1.eve_id) == [8711, 8712]
  end

  test "login with an existing character rejoins its user without a session" do
    {:ok, main} = Accounts.upsert_character(%{eve_id: 8721, name: "Main"})
    {:ok, _alt} = Accounts.login_character(%{eve_id: 8722, name: "Alt"}, main)

    {:ok, rejoined} = Accounts.login_character(%{eve_id: 8722, name: "Alt"})

    assert rejoined.user_id == main.user_id
    assert Enum.map(Accounts.list_account_characters(rejoined), & &1.eve_id) == [8721, 8722]
  end

  test "list_characters_by_eve_ids/1 returns session characters without the demo" do
    {:ok, _} = Accounts.upsert_character(%{eve_id: 8601, name: "One"})
    {:ok, _} = Accounts.upsert_character(%{eve_id: 8602, name: "Two"})

    assert Enum.map(Accounts.list_characters_by_eve_ids([8601, 8602, 999_999]), & &1.eve_id) ==
             [8601, 8602]

    assert Accounts.list_characters_by_eve_ids([]) == []
  end

  test "admin_exists?/0 ignores the demo character" do
    refute Accounts.admin_exists?()

    {:ok, _demo} =
      Accounts.upsert_character(%{
        eve_id: Ztripwire.Demo.character_eve_id(),
        name: Ztripwire.Demo.character_name(),
        is_admin: true
      })

    refute Accounts.admin_exists?()

    {:ok, _real} = Accounts.upsert_character(%{eve_id: 5555, name: "Real", is_admin: true})
    assert Accounts.admin_exists?()
  end

  test "claim_admin/1 promotes the first character and then refuses" do
    {:ok, character} = Accounts.upsert_character(@valid_attrs)
    refute Accounts.admin_exists?()

    assert {:ok, admin} = Accounts.claim_admin(character)
    assert admin.is_admin
    assert Accounts.admin_exists?()

    {:ok, other} = Accounts.upsert_character(%{eve_id: 6789, name: "Other"})
    assert {:error, :admin_exists} = Accounts.claim_admin(other)
    refute Accounts.get_character(other.id).is_admin
  end

  test "claim_admin/1 leaves existing admins untouched" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 1111, name: "Admin", is_admin: true})

    assert {:ok, ^character} = Accounts.claim_admin(character)
  end

  test "claim_admin/1 promotes every character on the same account" do
    {:ok, main} =
      Accounts.upsert_character(%{eve_id: 8101, name: "Account Main", owner_hash: "account-1"})

    {:ok, alt} =
      Accounts.upsert_character(%{eve_id: 8102, name: "Account Alt", owner_hash: "account-1"})

    assert {:ok, admin} = Accounts.claim_admin(main)
    assert admin.is_admin
    assert Accounts.get_character(alt.id).is_admin
    assert Accounts.account_admin?(alt)
  end

  test "ensure_admin/1 inherits admin from another character on the same account" do
    {:ok, main} =
      Accounts.upsert_character(%{eve_id: 8201, name: "Main", owner_hash: "account-2"})

    {:ok, alt} =
      Accounts.upsert_character(%{eve_id: 8202, name: "Alt", owner_hash: "account-2"})

    {:ok, _} = Accounts.claim_admin(main)
    {:ok, _} = Accounts.update_character(alt, %{is_admin: false})

    assert {:ok, promoted} = Accounts.ensure_admin(alt)
    assert promoted.is_admin
  end

  test "revoke_admin/1 demotes every character on the same account" do
    {:ok, main} =
      Accounts.upsert_character(%{eve_id: 8301, name: "Main", owner_hash: "account-3"})

    {:ok, alt} =
      Accounts.upsert_character(%{eve_id: 8302, name: "Alt", owner_hash: "account-3"})

    {:ok, admin} = Accounts.claim_admin(main)
    {:ok, _} = Accounts.revoke_admin(admin)

    refute Accounts.get_character(main.id).is_admin
    refute Accounts.get_character(alt.id).is_admin
  end

  test "claim_admin/2 requires the configured EVE client secret" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 7001, name: "Claim Char"})

    System.put_env("EVESSO_CLIENT_SECRET", "claim-secret")
    on_exit(fn -> System.delete_env("EVESSO_CLIENT_SECRET") end)

    assert {:error, :invalid_code} = Accounts.claim_admin(character, "wrong")
    refute Accounts.get_character(character.id).is_admin

    assert {:ok, admin} = Accounts.claim_admin(character, "claim-secret")
    assert admin.is_admin
  end

  test "ensure_admin/1 only promotes within the same user account" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 7002, name: "No Admin"})

    assert {:error, :no_admin} = Accounts.ensure_admin(character)

    {:ok, _admin} = Accounts.upsert_character(%{eve_id: 7003, name: "Admin", is_admin: true})

    assert {:error, :no_admin} = Accounts.ensure_admin(character)
    refute Accounts.get_character(character.id).is_admin
  end

  test "revoke_admin/1 demotes an admin" do
    {:ok, character} =
      Accounts.upsert_character(%{eve_id: 7004, name: "Demoted", is_admin: true})

    assert {:ok, updated} = Accounts.revoke_admin(character)
    refute updated.is_admin
  end

  test "branding/0 falls back to the first admin corporation" do
    {:ok, _} =
      Accounts.upsert_character(%{
        eve_id: 7101,
        name: "Branding Admin",
        is_admin: true,
        corporation_id: 98_000_401,
        corporation_name: "Fallback Corp"
      })

    assert %{corporation_id: 98_000_401, name: "Fallback Corp", image_url: image_url} =
             Accounts.branding()

    assert image_url == Ztripwire.EveImages.corporation_logo(98_000_401, 64)
  end

  test "set_branding/1 persists the selection and nil restores the default" do
    {:ok, _} =
      Accounts.upsert_character(%{
        eve_id: 7102,
        name: "Branding Admin",
        is_admin: true,
        corporation_id: 98_000_402,
        corporation_name: "Fallback Corp"
      })

    assert {:ok, _} =
             Accounts.set_branding(%{corporation_id: 98_000_403, name: "Selected Corp"})

    assert %{corporation_id: 98_000_403, name: "Selected Corp"} = Accounts.branding()

    assert {:ok, _} = Accounts.set_branding(nil)
    assert Accounts.branding() == nil
  end

  test "set_branding/1 rejects invalid selections" do
    assert {:error, :invalid} = Accounts.set_branding(%{})
    assert {:error, :invalid} = Accounts.set_branding("98000404")
  end
end
