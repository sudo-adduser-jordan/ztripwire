defmodule Ztripwire.Accounts do
  import Ecto.Query

  alias Ztripwire.Accounts.Branding
  alias Ztripwire.Accounts.Character
  alias Ztripwire.Masks.MaskMembership
  alias Ztripwire.Repo

  def get_character(id), do: Repo.get(Character, id)

  def delete_character(%Character{} = character), do: Repo.delete(character)

  def update_character(%Character{} = character, attrs) do
    character
    |> Character.changeset(attrs)
    |> Repo.update()
  end

  def clear_refresh_token(eve_id) do
    case get_character_by_eve_id(eve_id) do
      %Character{} = character ->
        character
        |> Character.changeset(%{refresh_token: nil})
        |> Repo.update()

      nil ->
        {:error, :not_found}
    end
  end

  def list_characters, do: Repo.all(Character)

  def list_account_characters(%Character{} = _character) do
    Repo.all(
      from(c in Character,
        where: c.eve_id != ^Ztripwire.Demo.character_eve_id(),
        order_by: [asc: c.id]
      )
    )
  end

  def get_character_by_eve_id(eve_id) do
    Repo.one(from(c in Character, where: c.eve_id == ^eve_id))
  end

  def get_character_by_name(name) when is_binary(name) do
    Repo.one(from(c in Character, where: c.name == ^name))
  end

  def bump_stats(%Character{id: id}, inc), do: bump_stats(id, inc)

  def bump_stats(id, inc) when is_integer(id) and is_list(inc) do
    case Enum.reject(inc, fn {_field, count} -> count == 0 end) do
      [] -> {0, nil}
      filtered -> Repo.update_all(from(c in Character, where: c.id == ^id), inc: filtered)
    end
  end

  def upsert_character(attrs) do
    eve_id = attrs[:eve_id] || attrs["eve_id"]

    character =
      case eve_id && get_character_by_eve_id(eve_id) do
        %Character{} = character -> character
        _ -> %Character{}
      end

    character
    |> Character.changeset(attrs)
    |> Repo.insert_or_update()
  end

  def attrs_from_ueberauth(%Ueberauth.Auth{} = auth) do
    %{
      eve_id: auth.uid,
      name: auth.info.name,
      refresh_token: auth.credentials.refresh_token,
      owner_hash: owner_hash(auth),
      scopes: auth.credentials.scopes || [],
      last_login_at: DateTime.utc_now() |> DateTime.truncate(:second)
    }
  end

  defp owner_hash(%Ueberauth.Auth{extra: %{raw_info: %{user: %{owner_hash: hash}}}})
       when is_binary(hash),
       do: hash

  defp owner_hash(_auth), do: nil

  def upsert_character_from_ueberauth(%Ueberauth.Auth{} = auth) do
    auth |> attrs_from_ueberauth() |> upsert_character()
  end

  def owner_changed?(%Character{owner_hash: previous}, %Character{owner_hash: current}) do
    is_binary(previous) and previous != current
  end

  def owner_changed?(_previous, _current), do: false

  def admin_exists? do
    Repo.exists?(
      from(c in Character,
        where: c.is_admin == true and c.eve_id != ^Ztripwire.Demo.character_eve_id()
      )
    )
  end

  def admin_allowlisted?(%Character{} = character) do
    character.eve_id in admin_character_ids() or
      (is_integer(character.corporation_id) and
         character.corporation_id in admin_corporation_ids())
  end

  def admin_allowlist_configured? do
    admin_character_ids() != [] or admin_corporation_ids() != []
  end

  def admin?(%Character{is_admin: true}), do: true
  def admin?(%Character{}), do: admin_exists?()
  def admin?(_character), do: false

  def account_admin?(_character), do: admin_exists?()

  def ensure_admin(%Character{} = character) do
    if admin_allowlisted?(character) or account_admin?(character) do
      promote_account(character)
    else
      {:error, :not_allowlisted}
    end
  end

  def revoke_admin(%Character{is_admin: true} = character) do
    demote_account(character)
  end

  def revoke_admin(%Character{} = character), do: {:ok, character}

  def claim_admin(%Character{is_admin: true} = character), do: {:ok, character}

  def claim_admin(%Character{} = character) do
    result =
      Repo.transaction(fn ->
        if admin_exists?() do
          Repo.rollback(:admin_exists)
        else
          case promote_account(character) do
            {:ok, updated} -> updated
            {:error, reason} -> Repo.rollback(reason)
          end
        end
      end)

    case result do
      {:ok, updated} -> {:ok, updated}
      {:error, reason} -> {:error, reason}
    end
  end

  defp promote_account(character) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    case Repo.update_all(account_query(character), set: [is_admin: true, updated_at: now]) do
      {0, _} -> {:error, :not_found}
      {_count, _} -> {:ok, Repo.get!(Character, character.id)}
    end
  end

  defp demote_account(character) do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    case Repo.update_all(account_query(character), set: [is_admin: false, updated_at: now]) do
      {0, _} -> {:ok, character}
      {_count, _} -> {:ok, Repo.get!(Character, character.id)}
    end
  end

  defp account_query(_character) do
    from(c in Character, where: c.eve_id != ^Ztripwire.Demo.character_eve_id())
  end

  defp admin_character_ids, do: env_ids("ZTRIPWIRE_ADMIN_CHARACTER_IDS")
  defp admin_corporation_ids, do: env_ids("ZTRIPWIRE_ADMIN_CORPORATION_IDS")

  defp env_ids(key) do
    key
    |> System.get_env()
    |> to_string()
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.flat_map(fn value ->
      case Integer.parse(value) do
        {id, ""} -> [id]
        _ -> []
      end
    end)
  end

  def branding do
    case Repo.get(Branding, 1) do
      %Branding{corporation_id: id, name: name} when is_integer(id) ->
        %{
          corporation_id: id,
          name: name || "Corporation #{id}",
          image_url: Ztripwire.EveImages.corporation_logo(id, 64)
        }

      %Branding{} ->
        nil

      nil ->
        legacy_branding()
    end
  end

  def set_branding(nil) do
    put_branding(%{corporation_id: nil, name: nil})
  end

  def set_branding(%{corporation_id: id, name: name}) when is_integer(id) do
    put_branding(%{corporation_id: id, name: name || "Corporation #{id}"})
  end

  def set_branding(_), do: {:error, :invalid}

  defp put_branding(attrs) do
    case Repo.get(Branding, 1) do
      nil -> %Branding{id: 1} |> Branding.changeset(attrs) |> Repo.insert()
      branding -> branding |> Branding.changeset(attrs) |> Repo.update()
    end
  end

  defp legacy_branding do
    query =
      from(c in Character,
        where: c.is_admin == true and not is_nil(c.corporation_id),
        order_by: [asc: c.id],
        limit: 1
      )

    case Repo.one(query) do
      %Character{corporation_id: id, corporation_name: corp_name, name: char_name}
      when is_integer(id) ->
        %{
          corporation_id: id,
          name: corp_name || char_name,
          image_url: Ztripwire.EveImages.corporation_logo(id, 64)
        }

      _ ->
        nil
    end
  end

  def list_corporations do
    Character
    |> where([c], not is_nil(c.corporation_id))
    |> select([c], {c.corporation_id, c.corporation_name})
    |> Repo.all()
    |> Enum.uniq_by(&elem(&1, 0))
    |> Enum.map(fn {id, name} -> %{id: id, name: name || "Corporation #{id}"} end)
    |> Enum.sort_by(& &1.name)
  end

  def list_characters_for_mask(mask_id) do
    Repo.all(
      from(c in Character,
        join: m in MaskMembership,
        on: m.character_id == c.id,
        where: m.mask_id == ^mask_id
      )
    )
  end
end
