defmodule Ztripwire.Data do
  alias Ztripwire.Accounts
  alias Ztripwire.Demo
  alias Ztripwire.Demo.State
  alias Ztripwire.Layouts
  alias Ztripwire.Mapping
  alias Ztripwire.Masks
  alias Ztripwire.Settings

  def list_maps_for_mask(:db, mask_id), do: Mapping.list_maps_for_mask(mask_id)
  def list_maps_for_mask(%State{} = state, mask_id), do: Demo.list_maps_for_mask(state, mask_id)

  def get_map!(:db, id), do: Mapping.get_map!(id)
  def get_map!(%State{} = state, id), do: Demo.get_map!(state, id)

  def get_map(:db, id), do: Mapping.get_map(id)
  def get_map(%State{} = state, id), do: Demo.get_map(state, id)

  def list_systems(:db, mask_id), do: Mapping.list_systems(mask_id)
  def list_systems(%State{} = state, mask_id), do: Demo.list_systems(state, mask_id)

  def list_visible_systems(:db, mask_id), do: Mapping.list_visible_systems(mask_id)

  def list_visible_systems(%State{} = state, mask_id),
    do: Demo.list_visible_systems(state, mask_id)

  def list_chain_systems(:db, map, show_all), do: Mapping.list_chain_systems(map, show_all)

  def list_chain_systems(%State{} = state, map, show_all),
    do: Demo.list_chain_systems(state, map, show_all)

  def get_system(:db, id), do: Mapping.get_system(id)
  def get_system(%State{} = state, id), do: Demo.get_system(state, id)

  def get_system!(:db, id), do: Mapping.get_system!(id)
  def get_system!(%State{} = state, id), do: Demo.get_system!(state, id)

  def list_connections_with_endpoints(:db, mask_id),
    do: Mapping.list_connections_with_endpoints(mask_id)

  def list_connections_with_endpoints(%State{} = state, mask_id),
    do: Demo.list_connections_with_endpoints(state, mask_id)

  def list_signatures(:db, system_id), do: Mapping.list_signatures(system_id)
  def list_signatures(%State{} = state, system_id), do: Demo.list_signatures(state, system_id)

  def list_wormhole_signatures(:db, mask_id), do: Mapping.list_wormhole_signatures(mask_id)

  def list_wormhole_signatures(%State{} = state, mask_id),
    do: Demo.list_wormhole_signatures(state, mask_id)

  def get_signature(:db, id), do: Mapping.get_signature(id)
  def get_signature(%State{} = state, id), do: Demo.get_signature(state, id)

  def get_signature!(:db, id), do: Mapping.get_signature!(id)
  def get_signature!(%State{} = state, id), do: Demo.get_signature!(state, id)

  def list_comments(:db, system_id), do: Mapping.list_comments(system_id)
  def list_comments(%State{} = state, system_id), do: Demo.list_comments(state, system_id)

  def get_comment!(:db, id), do: Mapping.get_comment!(id)
  def get_comment!(%State{} = state, id), do: Demo.get_comment!(state, id)

  def list_system_stats(:db, mask_id), do: Mapping.list_system_stats(mask_id)
  def list_system_stats(%State{} = state, mask_id), do: Demo.list_system_stats(state, mask_id)

  def list_favorite_candidates(:db, mask_id),
    do: Mapping.list_favorite_candidates(mask_id)

  def list_favorite_candidates(%State{} = state, mask_id),
    do: Demo.list_favorite_candidates(state, mask_id)

  def wormhole_link_target(:db, mask_id, solar, chain),
    do: Mapping.wormhole_link_target(mask_id, solar, chain)

  def wormhole_link_target(%State{} = state, mask_id, solar, chain),
    do: Demo.wormhole_link_target(state, mask_id, solar, chain)

  def occupants(:db, mask_id, mask), do: db_occupants(mask_id, mask)
  def occupants(%State{} = state, mask_id, _mask), do: Demo.occupants(state, mask_id)

  defp db_occupants(mask_id, mask) do
    mask_id
    |> Ztripwire.Tracking.list_occupants()
    |> Enum.filter(fn occupant ->
      case mask do
        %{kind: "corporation", eve_owner_id: corp_id} when is_integer(corp_id) ->
          occupant.corporation_id == corp_id

        %{kind: "alliance", eve_owner_id: alliance_id} when is_integer(alliance_id) ->
          occupant.alliance_id == alliance_id

        _ ->
          true
      end
    end)
  end

  def put_setting(:db, character, key, value),
    do: {Settings.update(character, %{key => value}), :db}

  def put_setting(%State{} = state, _character, key, value),
    do: Demo.put_setting(state, key, value)

  def put_settings(:db, character, attrs),
    do: {Settings.update(character, attrs), :db}

  def put_settings(%State{} = state, _character, attrs), do: Demo.put_settings(state, attrs)

  def list_layouts(:db, character), do: Layouts.list_layouts(character)
  def list_layouts(%State{} = state, _character), do: Demo.list_layouts(state)

  def get_layout(:db, character, id), do: Layouts.get_layout(character, id)
  def get_layout(%State{} = state, _character, id), do: Demo.get_layout(state, id)

  def arrangement(:db, character), do: Layouts.arrangement(character)
  def arrangement(%State{} = state, _character), do: Demo.arrangement(state)

  def resolve_active(:db, character), do: Layouts.resolve_active(character)
  def resolve_active(%State{} = state, _character), do: Demo.resolve_active(state)

  def put_arrangement(:db, character, widgets, active_id),
    do: {Layouts.put_arrangement(character, widgets, active_id), :db}

  def put_arrangement(%State{} = state, _character, widgets, active_id),
    do: Demo.put_arrangement(state, widgets, active_id)

  def reset_arrangement(:db, character), do: {Layouts.reset_arrangement(character), :db}
  def reset_arrangement(%State{} = state, _character), do: Demo.reset_arrangement(state)

  def clear_active(:db, character), do: {Layouts.clear_active(character), :db}

  def clear_active(%State{} = state, _character),
    do: Demo.put_setting(state, :active_layout, nil)

  def reset_layout(:db, character, visibility) do
    {Settings.update(character, Map.merge(%{widget_layout: nil, active_layout: nil}, visibility)),
     :db}
  end

  def reset_layout(%State{} = state, _character, visibility) do
    attrs = Map.merge(%{widget_layout: nil, active_layout: nil}, visibility)

    Enum.reduce(attrs, {{:ok, nil}, state}, fn {key, value}, {_result, state} ->
      Demo.put_setting(state, key, value)
    end)
  end

  def save_layout(:db, character, name, widgets),
    do: {Layouts.save_layout(character, name, widgets), :db}

  def save_layout(%State{} = state, _character, name, widgets),
    do: Demo.save_layout(state, name, widgets)

  def delete_layout(:db, character, id), do: {Layouts.delete_layout(character, id), :db}
  def delete_layout(%State{} = state, _character, id), do: Demo.delete_layout(state, id)

  def update_character(:db, id, attrs_fn) do
    result =
      with %{} = character <- Accounts.get_character(id),
           {:ok, updated} <- Accounts.update_character(character, attrs_fn.(character)) do
        {:ok, updated}
      else
        nil -> {:error, :not_found}
        {:error, changeset} -> {:error, changeset}
      end

    {result, :db}
  end

  def update_character(%State{} = state, id, attrs_fn) do
    Demo.update_character(state, id, attrs_fn)
  end

  def create_map(:db, attrs), do: {Mapping.create_map(attrs), :db}
  def create_map(%State{} = state, attrs), do: Demo.create_map(state, attrs)

  def update_map(:db, map, attrs), do: {Mapping.update_map(map, attrs), :db}
  def update_map(%State{} = state, map, attrs), do: Demo.update_map(state, map, attrs)

  def delete_map_full(:db, map), do: {Mapping.delete_map_full(map), :db}
  def delete_map_full(%State{} = state, map), do: Demo.delete_map_full(state, map)

  def add_system_to_map(data, map, attrs, opts \\ [])

  def add_system_to_map(:db, map, attrs, opts),
    do: {Mapping.add_system_to_map(map, attrs, opts), :db}

  def add_system_to_map(%State{} = state, map, attrs, opts),
    do: Demo.add_system_to_map(state, map, attrs, opts)

  def ensure_chain_system(:db, map, attrs), do: {Mapping.ensure_chain_system(map, attrs), :db}

  def ensure_chain_system(%State{} = state, map, attrs),
    do: Demo.ensure_chain_system(state, map, attrs)

  def update_system(:db, system, attrs), do: {Mapping.update_system(system, attrs), :db}
  def update_system(%State{} = state, system, attrs), do: Demo.update_system(state, system, attrs)

  def put_view_positions(:db, view, positions),
    do: {Mapping.put_view_positions(view, positions), :db}

  def put_view_positions(%State{} = state, view, positions),
    do: Demo.put_view_positions(state, view, positions)

  def delete_system(:db, system), do: {Mapping.delete_system(system), :db}
  def delete_system(%State{} = state, system), do: Demo.delete_system(state, system)

  def unhide_systems(:db, ids) do
    Mapping.unhide_systems(ids)
    {{:ok, nil}, :db}
  end

  def unhide_systems(%State{} = state, ids), do: Demo.unhide_systems(state, ids)

  def upsert_connection(data, mask_id, a, b, attrs \\ %{})

  def upsert_connection(:db, mask_id, a, b, attrs),
    do: {Mapping.upsert_connection(mask_id, a, b, attrs), :db}

  def upsert_connection(%State{} = state, mask_id, a, b, attrs),
    do: Demo.upsert_connection(state, mask_id, a, b, attrs)

  def update_connection(:db, connection, attrs),
    do: {Mapping.update_connection(connection, attrs), :db}

  def update_connection(%State{} = state, connection, attrs),
    do: Demo.update_connection(state, connection, attrs)

  def delete_connection(:db, connection), do: {Mapping.delete_connection(connection), :db}

  def delete_connection(%State{} = state, connection),
    do: Demo.delete_connection(state, connection)

  def sync_signature_to_connections(:db, map, system, old_code, new_code),
    do: {Mapping.sync_signature_to_connections(map, system, old_code, new_code), :db}

  def sync_signature_to_connections(%State{} = state, map, system, old_code, new_code),
    do: Demo.sync_signature_to_connections(state, map, system, old_code, new_code)

  def upsert_signatures(:db, system, entries, character),
    do: {Mapping.upsert_signatures(system, entries, character), :db}

  def upsert_signatures(%State{} = state, system, entries, character),
    do: Demo.upsert_signatures(state, system, entries, character)

  def create_signature(:db, system, attrs, character),
    do: {Mapping.create_signature(system, attrs, character), :db}

  def create_signature(%State{} = state, system, attrs, character),
    do: Demo.create_signature(state, system, attrs, character)

  def update_signature(:db, signature, attrs, character),
    do: {Mapping.update_signature(signature, attrs, character), :db}

  def update_signature(%State{} = state, signature, attrs, character),
    do: Demo.update_signature(state, signature, attrs, character)

  def delete_signature(:db, signature, character),
    do: {Mapping.delete_signature(signature, character), :db}

  def delete_signature(%State{} = state, signature, character),
    do: Demo.delete_signature(state, signature, character)

  def sync_map_after_signature_change(:db, system, deleted),
    do: {Mapping.sync_map_after_signature_change(system, deleted), :db}

  def sync_map_after_signature_change(%State{} = state, system, deleted),
    do: Demo.sync_map_after_signature_change(state, system, deleted)

  def create_comment(:db, system, attrs, character),
    do: {Mapping.create_comment(system, attrs, character), :db}

  def create_comment(%State{} = state, system, attrs, character),
    do: Demo.create_comment(state, system, attrs, character)

  def update_comment(:db, comment, attrs, character),
    do: {Mapping.update_comment(comment, attrs, character), :db}

  def update_comment(%State{} = state, comment, attrs, character),
    do: Demo.update_comment(state, comment, attrs, character)

  def delete_comment(:db, comment, character),
    do: {Mapping.delete_comment(comment, character), :db}

  def delete_comment(%State{} = state, comment, character),
    do: Demo.delete_comment(state, comment, character)

  def create_mask(:db, attrs, character) do
    result =
      with {:ok, mask} <- Masks.create_mask(attrs),
           {:ok, _} <- Masks.add_membership(mask, character) do
        {:ok, mask}
      end

    {result, :db}
  end

  def create_mask(%State{} = state, attrs, _character), do: Demo.create_mask(state, attrs)

  def delete_mask_full(:db, mask), do: {Masks.delete_mask_full(mask), :db}

  def delete_mask_full(%State{} = state, mask), do: Demo.delete_mask_full(state, mask)

  def add_mask_corporation(:db, mask, corporation_id, name),
    do: {Masks.add_mask_corporation(mask, corporation_id, name), :db}

  def add_mask_corporation(%State{} = state, mask, corporation_id, name),
    do: Demo.add_mask_corporation(state, mask, corporation_id, name)

  def remove_mask_corporation(:db, mask, corporation_id),
    do: {Masks.remove_mask_corporation(mask, corporation_id), :db}

  def remove_mask_corporation(%State{} = state, mask, corporation_id),
    do: Demo.remove_mask_corporation(state, mask, corporation_id)

  def mask_corporation_ids(:db, mask), do: Masks.mask_corporation_ids(mask)

  def mask_corporation_ids(%State{} = state, mask),
    do: Demo.mask_corporation_ids(state, mask)
end
