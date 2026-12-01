defmodule Ztripwire.Accounts do
  import Ecto.Query

  alias Ztripwire.Accounts.Branding
  alias Ztripwire.Accounts.Character
  alias Ztripwire.Accounts.User
  alias Ztripwire.Masks.MaskMembership
  alias Ztripwire.Repo

  def get_character(id), do: Repo.get(Character, id)

  def get_user(id), do: Repo.get(User, id)

  def create_user do
    %User{}
    |> Ecto.Changeset.change(%{})
    |> Repo.insert()
  end

  def delete_character(%Character{user_id: user_id} = character)
      when is_integer(user_id) do
    case Repo.delete(character) do
      {:ok, deleted} ->
        prune_user_if_empty(user_id)
        {:ok, deleted}

      error ->
        error
    end
  end

  def delete_character(%Character{} = character), do: Repo.delete(character)

  defp ensure_user_id(nil) do
    case create_user() do
      {:ok, user} -> user.id
      _ -> nil
    end
  end

  defp ensure_user_id(id) when is_integer(id) do
    case Repo.get(User, id) do
      %User{id: user_id} -> user_id
      nil -> ensure_user_id(nil)
    end
  end

  defp ensure_user_id(_), do: ensure_user_id(nil)

  defp sibling_user_id(owner_hash) when is_binary(owner_hash) and owner_hash != "" do
    Repo.one(
      from(c in Character,
        where: c.owner_hash == ^owner_hash and not is_nil(c.user_id),
        order_by: [asc: c.id],
        limit: 1,
        select: c.user_id
      )
    )
  end

  defp sibling_user_id(_), do: nil

  defp sibling_user_id_excluding(owner_hash, exclude_id)
       when is_binary(owner_hash) and owner_hash != "" and is_integer(exclude_id) do
    Repo.one(
      from(c in Character,
        where: c.owner_hash == ^owner_hash and not is_nil(c.user_id) and c.id != ^exclude_id,
        order_by: [asc: c.id],
        limit: 1,
        select: c.user_id
      )
    )
  end

  defp sibling_user_id_excluding(_, _), do: nil

  def update_character(%Character{} = character, attrs) do
    attrs_map = normalize_attrs(attrs)
    previous_user_id = character.user_id

    attrs_map =
      case Map.get(attrs_map, :user_id) || Map.get(attrs_map, "user_id") do
        id when is_integer(id) ->
          Map.put(attrs_map, :user_id, ensure_user_id(id))

        _ ->
          new_hash = Map.get(attrs_map, :owner_hash) || Map.get(attrs_map, "owner_hash")

          if is_binary(new_hash) and new_hash != "" and new_hash != character.owner_hash do
            case sibling_user_id_excluding(new_hash, character.id) do
              nil ->
                attrs_map

              sibling_id when sibling_id != previous_user_id ->
                Map.put(attrs_map, :user_id, sibling_id)

              _ ->
                attrs_map
            end
          else
            attrs_map
          end
      end

    case character |> Character.changeset(attrs_map) |> Repo.update() do
      {:ok, updated} ->
        if is_integer(previous_user_id) and is_integer(updated.user_id) and
             updated.user_id != previous_user_id do
          prune_user_if_empty(previous_user_id)
        end

        {:ok, updated}

      error ->
        error
    end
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

  def list_account_characters(%Character{user_id: user_id} = _character)
      when is_integer(user_id) do
    Repo.all(
      from(c in Character,
        where: c.user_id == ^user_id and c.eve_id != ^Ztripwire.Demo.character_eve_id(),
        order_by: [asc: c.id]
      )
    )
  end

  def list_account_characters(%Character{owner_hash: hash} = _character)
      when is_binary(hash) and hash != "" do
    Repo.all(
      from(c in Character,
        where: c.owner_hash == ^hash and c.eve_id != ^Ztripwire.Demo.character_eve_id(),
        order_by: [asc: c.id]
      )
    )
  end

  def list_account_characters(%Character{id: id}) do
    demo_eve_id = Ztripwire.Demo.character_eve_id()

    case Repo.get(Character, id) do
      %Character{eve_id: eve_id} = character when eve_id != demo_eve_id ->
        [character]

      _ ->
        []
    end
  end

  def list_characters_by_eve_ids(eve_ids) when is_list(eve_ids) do
    ids =
      eve_ids
      |> Enum.flat_map(fn
        id when is_integer(id) ->
          [id]

        id when is_binary(id) ->
          case Integer.parse(id) do
            {value, ""} -> [value]
            _ -> []
          end

        _ ->
          []
      end)
      |> Enum.uniq()

    case ids do
      [] ->
        []

      _ ->
        Repo.all(
          from(c in Character,
            where: c.eve_id in ^ids and c.eve_id != ^Ztripwire.Demo.character_eve_id(),
            order_by: [asc: c.id]
          )
        )
    end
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
    explicit_user_id = attrs[:user_id] || attrs["user_id"]
    owner_hash = attrs[:owner_hash] || attrs["owner_hash"]

    character =
      case eve_id && get_character_by_eve_id(eve_id) do
        %Character{} = character -> character
        _ -> %Character{}
      end

    user_id =
      cond do
        is_integer(explicit_user_id) -> ensure_user_id(explicit_user_id)
        is_integer(character.user_id) -> ensure_user_id(character.user_id)
        true -> sibling_user_id(owner_hash) || ensure_user_id(nil)
      end

    character
    |> Character.changeset(Map.put(normalize_attrs(attrs), :user_id, user_id))
    |> Repo.insert_or_update()
  end

  defp normalize_attrs(attrs) when is_list(attrs), do: Map.new(attrs)
  defp normalize_attrs(attrs) when is_map(attrs), do: attrs

  def login_character(attrs, current_character \\ nil) do
    eve_id = attrs[:eve_id] || attrs["eve_id"]
    owner_hash = attrs[:owner_hash] || attrs["owner_hash"]
    explicit_user_id = attrs[:user_id] || attrs["user_id"]

    existing =
      case eve_id && get_character_by_eve_id(eve_id) do
        %Character{} = character -> character
        _ -> nil
      end

    current_user_id =
      case current_character do
        %Character{user_id: id} when is_integer(id) ->
          ensure_user_id(id)

        %Character{id: id} when is_integer(id) ->
          case Repo.get(Character, id) do
            %Character{user_id: user_id} when is_integer(user_id) -> ensure_user_id(user_id)
            _ -> nil
          end

        _ ->
          nil
      end

    target_user_id =
      cond do
        is_integer(current_user_id) ->
          current_user_id

        is_integer(explicit_user_id) ->
          ensure_user_id(explicit_user_id)

        not is_nil(existing) and is_integer(existing.user_id) ->
          ensure_user_id(existing.user_id)

        true ->
          sibling_user_id(owner_hash) || ensure_user_id(nil)
      end

    previous_user_id =
      case existing do
        %Character{user_id: id} when is_integer(id) and id != target_user_id -> id
        _ -> nil
      end

    base = existing || %Character{}

    case base
         |> Character.changeset(Map.put(normalize_attrs(attrs), :user_id, target_user_id))
         |> Repo.insert_or_update() do
      {:ok, character} ->
        if is_integer(previous_user_id), do: prune_user_if_empty(previous_user_id)
        {:ok, character}

      {:error, _} = error ->
        error
    end
  end

  defp prune_user_if_empty(user_id) when is_integer(user_id) do
    unless Repo.exists?(from(c in Character, where: c.user_id == ^user_id)) do
      case Repo.get(User, user_id) do
        %User{} = user -> Repo.delete(user)
        _ -> {:error, :not_found}
      end
    end

    :ok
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

  def upsert_character_from_ueberauth(%Ueberauth.Auth{} = auth, current_character \\ nil) do
    auth |> attrs_from_ueberauth() |> login_character(current_character)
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

  def admin?(%Character{is_admin: true}), do: true
  def admin?(%Character{} = character), do: account_admin?(character)
  def admin?(_character), do: false

  def account_admin?(%Character{user_id: user_id})
      when is_integer(user_id) do
    Repo.exists?(
      from(c in Character,
        where:
          c.user_id == ^user_id and c.is_admin == true and
            c.eve_id != ^Ztripwire.Demo.character_eve_id()
      )
    )
  end

  def account_admin?(%Character{owner_hash: hash})
      when is_binary(hash) and hash != "" do
    Repo.exists?(
      from(c in Character,
        where:
          c.owner_hash == ^hash and c.is_admin == true and
            c.eve_id != ^Ztripwire.Demo.character_eve_id()
      )
    )
  end

  def account_admin?(%Character{id: id}) when is_integer(id) do
    case Repo.get(Character, id) do
      %Character{is_admin: true} -> true
      _ -> false
    end
  end

  def account_admin?(_character), do: false

  def ensure_admin(%Character{} = character) do
    if account_admin?(character) do
      promote_account(character)
    else
      {:error, :no_admin}
    end
  end

  def revoke_admin(%Character{is_admin: true} = character) do
    demote_account(character)
  end

  def revoke_admin(%Character{} = character), do: {:ok, character}

  def claim_admin(%Character{} = character, code) do
    if Ztripwire.SSO.claim_code_valid?(code) do
      claim_admin(character)
    else
      {:error, :invalid_code}
    end
  end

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

  defp account_query(%Character{user_id: user_id}) when is_integer(user_id) do
    from(c in Character,
      where: c.user_id == ^user_id and c.eve_id != ^Ztripwire.Demo.character_eve_id()
    )
  end

  defp account_query(%Character{owner_hash: hash}) when is_binary(hash) and hash != "" do
    from(c in Character,
      where: c.owner_hash == ^hash and c.eve_id != ^Ztripwire.Demo.character_eve_id()
    )
  end

  defp account_query(%Character{id: id}) when is_integer(id) do
    from(c in Character, where: c.id == ^id)
  end

  defp account_query(_character) do
    from(c in Character, where: c.eve_id != ^Ztripwire.Demo.character_eve_id())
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
    |> group_by([c], [c.corporation_id, c.corporation_name])
    |> select([c], {c.corporation_id, c.corporation_name})
    |> order_by([c], asc: c.corporation_name)
    |> Repo.all()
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
