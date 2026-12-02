defmodule Ztripwire.Masks do
  import Ecto.Query

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Mapping
  alias Ztripwire.Masks.{Mask, MaskCorporation, MaskMembership}
  alias Ztripwire.Repo

  def ensure_personal_mask(%Character{}) do
    case Repo.one(from(m in Mask, where: m.kind == "personal", order_by: [asc: m.id], limit: 1)) do
      %Mask{} = mask ->
        {:ok, mask}

      nil ->
        %Mask{}
        |> Mask.changeset(%{name: "Private", kind: "personal"})
        |> Repo.insert()
    end
  end

  def ensure_public_mask do
    case Repo.one(from(m in Mask, where: m.kind == "public", order_by: [asc: m.id], limit: 1)) do
      %Mask{} = mask ->
        {:ok, mask}

      nil ->
        %Mask{}
        |> Mask.changeset(%{name: "Public", kind: "public"})
        |> Repo.insert()
    end
  end

  def ensure_corporation_mask(%Character{corporation_id: nil}), do: {:error, :no_corporation}

  def ensure_corporation_mask(%Character{
        corporation_id: corporation_id,
        corporation_name: corporation_name
      })
      when is_integer(corporation_id) do
    corporation_mask_ids =
      from(mc in MaskCorporation, where: mc.corporation_id == ^corporation_id, select: mc.mask_id)

    case Repo.one(
           from(m in Mask,
             where:
               m.kind == "corporation" and
                 (m.eve_owner_id == ^corporation_id or m.id in subquery(corporation_mask_ids)),
             order_by: [asc: m.id],
             limit: 1
           )
         ) do
      %Mask{} = mask ->
        {:ok, mask}

      nil ->
        Repo.transaction(fn ->
          {:ok, mask} =
            %Mask{}
            |> Mask.changeset(%{
              name: corporation_name || "Corporation #{corporation_id}",
              kind: "corporation",
              eve_owner_id: corporation_id,
              owner_type: "corporation"
            })
            |> Repo.insert()

          {:ok, _} = insert_mask_corporation(mask, corporation_id, corporation_name)
          mask
        end)
        |> case do
          {:ok, mask} -> {:ok, mask}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  def ensure_alliance_mask(%Character{alliance_id: nil}), do: {:error, :no_alliance}

  def ensure_alliance_mask(%Character{alliance_id: alliance_id, alliance_name: alliance_name}) do
    case Repo.one(from(m in Mask, where: m.kind == "alliance" and m.eve_owner_id == ^alliance_id)) do
      %Mask{} = mask ->
        {:ok, mask}

      nil ->
        %Mask{}
        |> Mask.changeset(%{
          name: alliance_name || "Alliance #{alliance_id}",
          kind: "alliance",
          eve_owner_id: alliance_id,
          owner_type: "alliance"
        })
        |> Repo.insert()
    end
  end

  def create_mask(attrs) do
    %Mask{} |> Mask.changeset(attrs) |> Repo.insert()
  end

  def add_mask_corporation(%Mask{} = mask, corporation_id, name)
      when is_integer(corporation_id) do
    Repo.transaction(fn ->
      mask = Repo.get!(Mask, mask.id)
      {:ok, _} = upsert_mask_corporation(mask, corporation_id, name)
      {:ok, mask} = scope_mask_to_corporation(mask, corporation_id)
      mask
    end)
    |> case do
      {:ok, mask} -> {:ok, mask}
      {:error, reason} -> {:error, reason}
    end
  end

  def remove_mask_corporation(%Mask{} = mask, corporation_id) when is_integer(corporation_id) do
    Repo.transaction(fn ->
      mask = Repo.get!(Mask, mask.id)

      Repo.delete_all(
        from(mc in MaskCorporation,
          where: mc.mask_id == ^mask.id and mc.corporation_id == ^corporation_id
        )
      )

      {:ok, mask} = reselect_corporation_owner(mask, corporation_id)
      mask
    end)
    |> case do
      {:ok, mask} -> {:ok, mask}
      {:error, reason} -> {:error, reason}
    end
  end

  def list_mask_corporations(mask_id) do
    Repo.all(
      from(mc in MaskCorporation,
        where: mc.mask_id == ^mask_id,
        order_by: [asc: mc.name, asc: mc.corporation_id]
      )
    )
  end

  def mask_corporations_for_masks(mask_ids) when is_list(mask_ids) do
    Repo.all(
      from(mc in MaskCorporation,
        where: mc.mask_id in ^mask_ids,
        order_by: [asc: mc.name, asc: mc.corporation_id]
      )
    )
    |> Enum.group_by(& &1.mask_id)
  end

  def mask_corporation_ids(%Mask{kind: "corporation"} = mask) do
    ids =
      Repo.all(
        from(mc in MaskCorporation,
          where: mc.mask_id == ^mask.id,
          select: mc.corporation_id
        )
      )

    Enum.uniq(List.wrap(mask.eve_owner_id) ++ ids)
  end

  def mask_corporation_ids(%Mask{}), do: []

  defp insert_mask_corporation(%Mask{} = mask, corporation_id, name) do
    %MaskCorporation{}
    |> MaskCorporation.changeset(%{
      mask_id: mask.id,
      corporation_id: corporation_id,
      name: name
    })
    |> Repo.insert(on_conflict: :nothing)
  end

  defp upsert_mask_corporation(%Mask{} = mask, corporation_id, name) do
    %MaskCorporation{}
    |> MaskCorporation.changeset(%{
      mask_id: mask.id,
      corporation_id: corporation_id,
      name: name
    })
    |> Repo.insert(
      Ztripwire.Repo.Upsert.conflict_options({:replace, [:name]}, [:mask_id, :corporation_id])
    )
  end

  defp scope_mask_to_corporation(%Mask{kind: "custom"} = mask, corporation_id) do
    mask
    |> Mask.changeset(%{
      kind: "corporation",
      eve_owner_id: corporation_id,
      owner_type: "corporation"
    })
    |> Repo.update()
  end

  defp scope_mask_to_corporation(
         %Mask{kind: "corporation", eve_owner_id: nil} = mask,
         corporation_id
       ) do
    mask
    |> Mask.changeset(%{eve_owner_id: corporation_id, owner_type: "corporation"})
    |> Repo.update()
  end

  defp scope_mask_to_corporation(%Mask{} = mask, _corporation_id), do: {:ok, mask}

  defp reselect_corporation_owner(%Mask{kind: "corporation"} = mask, corporation_id) do
    if mask.eve_owner_id == corporation_id or is_nil(mask.eve_owner_id) do
      case list_mask_corporations(mask.id) do
        [%MaskCorporation{corporation_id: primary} | _] ->
          mask
          |> Mask.changeset(%{
            kind: "corporation",
            eve_owner_id: primary,
            owner_type: "corporation"
          })
          |> Repo.update()

        [] ->
          mask
          |> Mask.changeset(%{kind: "custom", eve_owner_id: nil, owner_type: nil})
          |> Repo.update()
      end
    else
      {:ok, mask}
    end
  end

  defp reselect_corporation_owner(%Mask{} = mask, _corporation_id), do: {:ok, mask}

  def get_mask(id), do: Repo.get(Mask, id)

  def delete_mask_full(%Mask{id: mask_id} = mask) do
    Repo.delete_all(from(m in Mapping.Map, where: m.mask_id == ^mask_id))
    :ok = Mapping.delete_mask_chain(mask_id)
    Repo.delete_all(from(mm in MaskMembership, where: mm.mask_id == ^mask_id))
    Repo.delete(mask)
  end

  def remove_membership(%Mask{} = mask, %Character{} = character) do
    Repo.delete_all(
      from(mm in MaskMembership,
        where: mm.mask_id == ^mask.id and mm.character_id == ^character.id
      )
    )

    {:ok, :removed}
  end

  def member?(%Mask{} = mask, %Character{} = character) do
    Repo.exists?(
      from(mm in MaskMembership,
        where: mm.mask_id == ^mask.id and mm.character_id == ^character.id
      )
    )
  end

  def add_membership(%Mask{} = mask, %Character{} = character) do
    %MaskMembership{mask_id: mask.id, character_id: character.id}
    |> MaskMembership.changeset(%{})
    |> Repo.insert(on_conflict: :nothing)
  end

  def list_masks_for_characters(characters) when is_list(characters) do
    character_ids = Enum.map(characters, & &1.id)
    corporation_ids = characters |> Enum.map(& &1.corporation_id) |> Enum.reject(&is_nil/1)
    alliance_ids = characters |> Enum.map(& &1.alliance_id) |> Enum.reject(&is_nil/1)

    member_mask_ids =
      from(mm in MaskMembership, where: mm.character_id in ^character_ids, select: mm.mask_id)

    corporation_mask_ids =
      from(mc in MaskCorporation,
        where: mc.corporation_id in ^corporation_ids,
        select: mc.mask_id
      )

    from(m in Mask,
      where: m.kind != "demo",
      where:
        m.kind in ["personal", "public"] or
          m.id in subquery(corporation_mask_ids) or
          (m.kind == "corporation" and m.eve_owner_id in ^corporation_ids) or
          (m.kind == "alliance" and m.eve_owner_id in ^alliance_ids) or
          m.id in subquery(member_mask_ids)
    )
    |> Repo.all()
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def list_admin_masks(_character_id) do
    from(m in Mask, where: m.kind not in ["personal", "demo"])
    |> Repo.all()
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def list_masks_for_character(character_id) do
    Repo.all(
      from(m in Mask,
        join: mm in MaskMembership,
        on: mm.mask_id == m.id,
        where: mm.character_id == ^character_id,
        distinct: true
      )
    )
  end

  def list_masks do
    from(m in Mask, where: m.kind != "demo")
    |> Repo.all()
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def prune_orphan_masks, do: prune_orphan_masks(nil)

  def prune_orphan_masks(owner_ids) when is_list(owner_ids) or is_nil(owner_ids) do
    if unknown_corporations?() do
      []
    else
      corporation_ids =
        Repo.all(
          from c in Character, where: not is_nil(c.corporation_id), select: c.corporation_id
        )

      alliance_ids =
        Repo.all(from c in Character, where: not is_nil(c.alliance_id), select: c.alliance_id)

      orphaned =
        Mask
        |> orphaned_masks_query(corporation_ids, alliance_ids)
        |> filter_owner_ids(owner_ids)
        |> Repo.all()

      Enum.map(orphaned, fn mask ->
        {:ok, _} = delete_mask_full(mask)
        mask
      end)
    end
  end

  defp orphaned_masks_query(query, corporation_ids, alliance_ids) do
    corporation_mask_ids =
      from(mc in MaskCorporation,
        where: mc.corporation_id in ^corporation_ids,
        select: mc.mask_id
      )

    where(
      query,
      [m],
      (m.kind == "corporation" and m.eve_owner_id not in ^corporation_ids and
         m.id not in subquery(corporation_mask_ids)) or
        (m.kind == "alliance" and m.eve_owner_id not in ^alliance_ids)
    )
  end

  defp filter_owner_ids(query, nil), do: query

  defp filter_owner_ids(query, owner_ids) do
    corporation_mask_ids =
      from(mc in MaskCorporation, where: mc.corporation_id in ^owner_ids, select: mc.mask_id)

    where(
      query,
      [m],
      m.eve_owner_id in ^owner_ids or m.id in subquery(corporation_mask_ids)
    )
  end

  defp unknown_corporations? do
    Repo.exists?(
      from c in Character,
        where:
          is_nil(c.corporation_id) and
            (not is_nil(c.last_login_at) or not is_nil(c.refresh_token))
    )
  end

  defp kind_rank("personal"), do: 0
  defp kind_rank("public"), do: 1
  defp kind_rank("corporation"), do: 2
  defp kind_rank("alliance"), do: 3
  defp kind_rank("custom"), do: 4
  defp kind_rank("demo"), do: 5
  defp kind_rank(_), do: 6
end
