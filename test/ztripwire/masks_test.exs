defmodule Ztripwire.MasksTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.{Accounts, Mapping, Masks}

  test "ensure_personal_mask/1 creates one global Private mask" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 1, name: "Tester"})
    {:ok, other} = Accounts.upsert_character(%{eve_id: 11, name: "Other Tester"})

    {:ok, mask} = Masks.ensure_personal_mask(character)
    assert mask.kind == "personal"
    assert mask.name == "Private"
    assert is_nil(mask.owner_character_id)

    {:ok, reused} = Masks.ensure_personal_mask(other)
    assert reused.id == mask.id
  end

  test "add_membership/2 is idempotent" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 2, name: "Tester Two"})
    {:ok, mask} = Masks.ensure_personal_mask(character)

    assert {:ok, _} = Masks.add_membership(mask, character)
    assert {:ok, _} = Masks.add_membership(mask, character)

    assert length(Masks.list_masks_for_character(character.id)) == 1
  end

  test "list_masks/0 returns every non-demo mask ordered by kind then name" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 6, name: "Tester Six"})
    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, corp_z} = Masks.create_mask(%{name: "Zeta Corp", kind: "corporation"})
    {:ok, corp_a} = Masks.create_mask(%{name: "Alpha Corp", kind: "corporation"})
    {:ok, alliance} = Masks.create_mask(%{name: "Big Alliance", kind: "alliance"})
    _demo = Ztripwire.TestFixtures.demo_mask()

    masks = Masks.list_masks()

    assert Enum.map(masks, & &1.id) == [personal.id, corp_a.id, corp_z.id, alliance.id]
    refute Enum.any?(masks, &(&1.kind == "demo"))
  end

  test "list_masks_for_characters/1 keeps personal, owned corp/alliance and member masks" do
    {:ok, character} =
      Accounts.upsert_character(%{
        eve_id: 21,
        name: "Visible Tester",
        corporation_id: 98_100_001,
        corporation_name: "Visible Corp",
        alliance_id: 99_100_001,
        alliance_name: "Visible Alliance"
      })

    {:ok, other} =
      Accounts.upsert_character(%{
        eve_id: 22,
        name: "Hidden Tester",
        corporation_id: 98_100_002
      })

    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, corp} = Masks.ensure_corporation_mask(character)
    {:ok, alliance} = Masks.ensure_alliance_mask(character)
    {:ok, foreign} = Masks.ensure_corporation_mask(other)
    {:ok, granted} = Masks.create_mask(%{name: "Granted", kind: "corporation"})
    {:ok, _} = Masks.add_membership(granted, character)
    _demo = Ztripwire.TestFixtures.demo_mask()

    ids = [character] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)

    assert personal.id in ids
    assert corp.id in ids
    assert alliance.id in ids
    assert granted.id in ids
    refute foreign.id in ids
  end

  test "list_masks_for_characters/1 unions the session characters" do
    {:ok, one} =
      Accounts.upsert_character(%{eve_id: 23, name: "One", corporation_id: 98_100_003})

    {:ok, two} =
      Accounts.upsert_character(%{eve_id: 24, name: "Two", corporation_id: 98_100_004})

    {:ok, one_mask} = Masks.ensure_corporation_mask(one)
    {:ok, two_mask} = Masks.ensure_corporation_mask(two)

    ids = [one, two] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)

    assert one_mask.id in ids
    assert two_mask.id in ids
  end

  test "a map can be created under a personal mask and systems added to it" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 3, name: "Tester Three"})
    {:ok, mask} = Masks.ensure_personal_mask(character)

    {:ok, map} = Mapping.create_map(%{name: "Home Chain", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{
        solar_system_id: 31_000_000,
        name: "J150321",
        x: 100.0,
        y: 50.0
      })

    assert [%Mapping.MapSystem{} = loaded] = Mapping.list_systems(map.mask_id)
    assert loaded.id == system.id
    assert loaded.name == "J150321"
  end

  test "signature changeset validates format and uniqueness per system" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 4, name: "Tester Four"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Sig Map", mask_id: mask.id})
    {:ok, system} = Mapping.add_system_to_map(map, %{solar_system_id: 1, name: "J000000"})

    changeset = signature_changeset(system, %{sig_id: "abc-123"})
    assert changeset.valid?

    assert {:ok, _} = Repo.insert(changeset)

    duplicate = signature_changeset(system, %{sig_id: "ABC-123"})
    assert {:error, _} = Repo.insert(duplicate)

    invalid = signature_changeset(system, %{sig_id: "nope"})
    refute invalid.valid?
  end

  test "delete_mask_full/1 hard-deletes the mask with maps and memberships" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 5, name: "Admin Tester"})
    {:ok, mask} = Masks.ensure_personal_mask(character)
    {:ok, map} = Mapping.create_map(%{name: "Gone Chain", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: 31_000_099, name: "J999999"})

    {:ok, _} = Masks.add_membership(mask, character)

    assert {:ok, _} = Masks.delete_mask_full(mask)

    assert Masks.list_masks_for_character(character.id) == []
    assert Mapping.list_maps_for_mask(mask.id) == []
    assert Mapping.list_systems(map.mask_id) == []
    assert Mapping.list_signatures(system.id) == []
  end

  test "prune_orphan_masks/0 removes masks with no character in their corporation or alliance" do
    {:ok, character} =
      Accounts.upsert_character(%{
        eve_id: 7,
        name: "Corp Pilot Seven",
        corporation_id: 98_000_010,
        alliance_id: 99_000_010
      })

    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, corp} = Masks.ensure_corporation_mask(character)
    {:ok, alliance} = Masks.ensure_alliance_mask(character)
    {:ok, ownerless} = Masks.create_mask(%{name: "Ownerless Corp", kind: "corporation"})
    {:ok, corp_map} = Mapping.create_map(%{name: "Corp Chain", mask_id: corp.id})
    _demo = Ztripwire.TestFixtures.demo_mask()

    assert Masks.prune_orphan_masks() == []

    {:ok, _} =
      Accounts.update_character(character, %{corporation_id: 98_000_011, alliance_id: nil})

    pruned = Masks.prune_orphan_masks()

    assert Enum.sort(Enum.map(pruned, & &1.id)) == Enum.sort([corp.id, alliance.id])
    assert Mapping.list_maps_for_mask(corp_map.mask_id) == []

    assert Enum.sort(Enum.map(Masks.list_masks(), & &1.id)) ==
             Enum.sort([personal.id, ownerless.id])
  end

  test "prune_orphan_masks/0 keeps a corporation mask while another character matches" do
    {:ok, one} =
      Accounts.upsert_character(%{
        eve_id: 8,
        name: "Corp Pilot Eight",
        corporation_id: 98_000_020
      })

    {:ok, two} =
      Accounts.upsert_character(%{
        eve_id: 9,
        name: "Corp Pilot Nine",
        corporation_id: 98_000_020
      })

    {:ok, mask} = Masks.ensure_corporation_mask(one)

    {:ok, _} = Accounts.update_character(one, %{corporation_id: 98_000_021})

    assert Masks.prune_orphan_masks() == []
    assert Enum.any?(Masks.list_masks(), &(&1.id == mask.id))

    {:ok, _} = Accounts.delete_character(two)

    assert [%{id: id}] = Masks.prune_orphan_masks()
    assert id == mask.id
  end

  test "prune_orphan_masks/0 keeps a mask while another corporation matches" do
    {:ok, one} =
      Accounts.upsert_character(%{
        eve_id: 8_001,
        name: "Multi Corp One",
        corporation_id: 98_000_050
      })

    {:ok, two} =
      Accounts.upsert_character(%{
        eve_id: 8_002,
        name: "Multi Corp Two",
        corporation_id: 98_000_051
      })

    {:ok, mask} = Masks.ensure_corporation_mask(one)
    {:ok, _} = Masks.add_mask_corporation(mask, 98_000_051, "Second Corp")

    {:ok, _} = Accounts.update_character(one, %{corporation_id: 98_000_052})

    assert Masks.prune_orphan_masks() == []
    assert Enum.any?(Masks.list_masks(), &(&1.id == mask.id))

    {:ok, _} = Accounts.update_character(two, %{corporation_id: 98_000_053})

    assert [%{id: id}] = Masks.prune_orphan_masks()
    assert id == mask.id
    assert Masks.list_mask_corporations(mask.id) == []
  end

  test "prune_orphan_masks/0 skips while any character corporation is unknown" do
    {:ok, known} =
      Accounts.upsert_character(%{
        eve_id: 10,
        name: "Known Corp Pilot",
        corporation_id: 98_000_030
      })

    {:ok, unknown} =
      Accounts.upsert_character(%{
        eve_id: 11,
        name: "Unsynced Pilot",
        last_login_at: DateTime.utc_now() |> DateTime.truncate(:second)
      })

    {:ok, mask} = Masks.ensure_corporation_mask(known)

    {:ok, alliance} =
      Masks.create_mask(%{name: "Orphan Alliance", kind: "alliance", eve_owner_id: 99_000_030})

    assert Masks.prune_orphan_masks() == []
    assert Enum.any?(Masks.list_masks(), &(&1.id == mask.id))
    assert Enum.any?(Masks.list_masks(), &(&1.id == alliance.id))

    {:ok, _} = Accounts.update_character(unknown, %{corporation_id: 98_000_031})

    assert Enum.map(Masks.prune_orphan_masks(), & &1.id) == [alliance.id]
    assert Enum.any?(Masks.list_masks(), &(&1.id == mask.id))
  end

  test "ensure_public_mask/0 seeds one reusable Public mask" do
    {:ok, mask} = Masks.ensure_public_mask()
    assert mask.kind == "public"
    assert mask.name == "Public"

    assert {:ok, reused} = Masks.ensure_public_mask()
    assert reused.id == mask.id
  end

  test "public masks reach every character while custom masks need a membership" do
    {:ok, one} = Accounts.upsert_character(%{eve_id: 12, name: "Public One"})
    {:ok, two} = Accounts.upsert_character(%{eve_id: 13, name: "Public Two"})
    {:ok, public} = Masks.ensure_public_mask()
    {:ok, custom} = Masks.create_mask(%{name: "Ops", kind: "custom"})
    {:ok, _} = Masks.add_membership(custom, one)

    one_ids = [one] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    two_ids = [two] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)

    assert public.id in one_ids
    assert public.id in two_ids
    assert custom.id in one_ids
    refute custom.id in two_ids
  end

  test "add_mask_corporation/3 scopes a mask to several corporations" do
    {:ok, member} =
      Accounts.upsert_character(%{
        eve_id: 14,
        name: "Corp Member",
        corporation_id: 98_000_040
      })

    {:ok, outsider} =
      Accounts.upsert_character(%{
        eve_id: 15,
        name: "Outsider",
        corporation_id: 98_000_041
      })

    {:ok, third} =
      Accounts.upsert_character(%{
        eve_id: 16,
        name: "Third Pilot",
        corporation_id: 98_000_042
      })

    {:ok, mask} = Masks.create_mask(%{name: "Shared Ops", kind: "custom"})
    {:ok, _} = Masks.add_membership(mask, outsider)

    {:ok, scoped} = Masks.add_mask_corporation(mask, 98_000_040, "Member Corp")
    assert scoped.kind == "corporation"
    assert scoped.eve_owner_id == 98_000_040
    assert scoped.owner_type == "corporation"

    assert [%{corporation_id: 98_000_040, name: "Member Corp"}] =
             Masks.list_mask_corporations(mask.id)

    member_ids = [member] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    outsider_ids = [outsider] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    third_ids = [third] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)

    assert mask.id in member_ids
    assert mask.id in outsider_ids
    refute mask.id in third_ids

    {:ok, _} = Masks.add_mask_corporation(mask, 98_000_042, "Third Corp")

    third_ids = [third] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    assert mask.id in third_ids
    assert Masks.get_mask(mask.id).eve_owner_id == 98_000_040

    {:ok, _} = Masks.remove_mask_corporation(mask, 98_000_040)

    member_ids = [member] |> Masks.list_masks_for_characters() |> Enum.map(& &1.id)
    refute mask.id in member_ids
    assert Masks.get_mask(mask.id).eve_owner_id == 98_000_042

    {:ok, cleared} = Masks.remove_mask_corporation(Masks.get_mask(mask.id), 98_000_042)
    assert cleared.kind == "custom"
    assert is_nil(cleared.eve_owner_id)
    assert is_nil(cleared.owner_type)
  end

  test "list_admin_masks/1 exposes every non-personal mask" do
    {:ok, character} = Accounts.upsert_character(%{eve_id: 16, name: "Admin Sixteen"})
    {:ok, personal} = Masks.ensure_personal_mask(character)
    {:ok, public} = Masks.ensure_public_mask()
    {:ok, member} = Masks.create_mask(%{name: "Member Mask", kind: "custom"})
    {:ok, _} = Masks.add_membership(member, character)
    {:ok, foreign} = Masks.create_mask(%{name: "Foreign Mask", kind: "custom"})
    _demo = Ztripwire.TestFixtures.demo_mask()

    ids = character.id |> Masks.list_admin_masks() |> Enum.map(& &1.id)

    refute personal.id in ids
    assert public.id in ids
    assert member.id in ids
    assert foreign.id in ids
    refute Enum.any?(Masks.list_admin_masks(character.id), &(&1.kind == "demo"))
  end

  defp signature_changeset(system, attrs) do
    Mapping.Signature.changeset(
      %Mapping.Signature{},
      Map.merge(%{map_system_id: system.id}, attrs)
    )
  end
end
