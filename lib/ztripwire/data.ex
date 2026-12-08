defmodule Ztripwire.Data do
  alias Ztripwire.Accounts
  alias Ztripwire.Demo
  alias Ztripwire.Demo.State
  alias Ztripwire.Layouts
  alias Ztripwire.Mapping
  alias Ztripwire.Masks
  alias Ztripwire.Settings

  def list_maps_for_mask(data, mask_id),
    do: read(data, Mapping, :list_maps_for_mask, [mask_id])

  def get_map!(data, id), do: read(data, Mapping, :get_map!, [id])

  def get_map(data, id), do: read(data, Mapping, :get_map, [id])

  def list_systems(data, mask_id), do: read(data, Mapping, :list_systems, [mask_id])

  def list_visible_systems(data, mask_id),
    do: read(data, Mapping, :list_visible_systems, [mask_id])

  def list_chain_systems(data, map, show_all),
    do: read(data, Mapping, :list_chain_systems, [map, show_all])

  def get_system(data, id), do: read(data, Mapping, :get_system, [id])

  def get_system!(data, id), do: read(data, Mapping, :get_system!, [id])

  def list_connections_with_endpoints(data, mask_id),
    do: read(data, Mapping, :list_connections_with_endpoints, [mask_id])

  def list_signatures(data, system_id),
    do: read(data, Mapping, :list_signatures, [system_id])

  def signature_system_ids(:db, mask_id), do: Mapping.signature_system_ids(mask_id)

  def signature_system_ids(%State{} = state, mask_id),
    do: Demo.signature_system_ids(state, mask_id)

  def list_content_system_ids(:db, mask_id), do: Mapping.content_system_ids(mask_id)

  def list_content_system_ids(%State{} = state, mask_id),
    do: Demo.content_system_ids(state, mask_id)

  def list_wormhole_signatures(data, mask_id),
    do: read(data, Mapping, :list_wormhole_signatures, [mask_id])

  def get_signature(data, id), do: read(data, Mapping, :get_signature, [id])

  def get_signature!(data, id), do: read(data, Mapping, :get_signature!, [id])

  def list_comments(data, system_id),
    do: read(data, Mapping, :list_comments, [system_id])

  def get_comment!(data, id), do: read(data, Mapping, :get_comment!, [id])

  def get_comment(data, id), do: read(data, Mapping, :get_comment, [id])

  def list_system_stats(data, mask_id),
    do: read(data, Mapping, :list_system_stats, [mask_id])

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

  def create_map(data, attrs), do: write(data, Mapping, :create_map, [attrs])

  def update_map(data, map, attrs), do: write(data, Mapping, :update_map, [map, attrs])

  def delete_map_full(data, map), do: write(data, Mapping, :delete_map_full, [map])

  def add_system_to_map(data, map, attrs, opts \\ []),
    do: write(data, Mapping, :add_system_to_map, [map, attrs, opts])

  def ensure_chain_system(data, map, attrs),
    do: write(data, Mapping, :ensure_chain_system, [map, attrs])

  def update_system(data, system, attrs),
    do: write(data, Mapping, :update_system, [system, attrs])

  def put_view_positions(data, view, positions),
    do: write(data, Mapping, :put_view_positions, [view, positions])

  def delete_system(data, system), do: write(data, Mapping, :delete_system, [system])

  def unhide_systems(:db, ids) do
    Mapping.unhide_systems(ids)
    {{:ok, nil}, :db}
  end

  def unhide_systems(%State{} = state, ids), do: Demo.unhide_systems(state, ids)

  def upsert_connection(data, mask_id, system_a_id, system_b_id, attrs \\ %{}),
    do: write(data, Mapping, :upsert_connection, [mask_id, system_a_id, system_b_id, attrs])

  def update_connection(data, connection, attrs),
    do: write(data, Mapping, :update_connection, [connection, attrs])

  def delete_connection(data, connection),
    do: write(data, Mapping, :delete_connection, [connection])

  def sync_signature_to_connections(data, map, system, old_code, new_code),
    do: write(data, Mapping, :sync_signature_to_connections, [map, system, old_code, new_code])

  def upsert_signatures(data, system, entries, character),
    do: write(data, Mapping, :upsert_signatures, [system, entries, character])

  def create_signature(data, system, attrs, character),
    do: write(data, Mapping, :create_signature, [system, attrs, character])

  def ensure_wormhole_signature(data, target, request, character),
    do: write(data, Mapping, :ensure_wormhole_signature, [target, request, character])

  def update_signature(data, signature, attrs, character),
    do: write(data, Mapping, :update_signature, [signature, attrs, character])

  def delete_signature(data, signature, character),
    do: write(data, Mapping, :delete_signature, [signature, character])

  def sync_map_after_signature_change(data, system, deleted),
    do: write(data, Mapping, :sync_map_after_signature_change, [system, deleted])

  def reconcile_mask(data, mask_id),
    do: write(data, Mapping, :reconcile_mask, [mask_id])

  def create_comment(data, system, attrs, character),
    do: write(data, Mapping, :create_comment, [system, attrs, character])

  def update_comment(data, comment, attrs, character),
    do: write(data, Mapping, :update_comment, [comment, attrs, character])

  def delete_comment(data, comment, character),
    do: write(data, Mapping, :delete_comment, [comment, character])

  def create_mask(:db, attrs, character) do
    result =
      with {:ok, mask} <- Masks.create_mask(attrs),
           {:ok, _} <- Masks.add_membership(mask, character) do
        {:ok, mask}
      end

    {result, :db}
  end

  def create_mask(%State{} = state, attrs, _character), do: Demo.create_mask(state, attrs)

  def delete_mask_full(data, mask), do: write(data, Masks, :delete_mask_full, [mask])

  def add_mask_corporation(data, mask, corporation_id, name),
    do: write(data, Masks, :add_mask_corporation, [mask, corporation_id, name])

  def remove_mask_corporation(data, mask, corporation_id),
    do: write(data, Masks, :remove_mask_corporation, [mask, corporation_id])

  def mask_corporation_ids(data, mask),
    do: read(data, Masks, :mask_corporation_ids, [mask])

  defp read(:db, module, fun, args), do: apply(module, fun, args)

  defp read(%State{} = state, _module, fun, args) do
    apply(Demo, fun, [state | args])
  end

  defp write(:db, module, fun, args), do: {apply(module, fun, args), :db}

  defp write(%State{} = state, _module, fun, args) do
    apply(Demo, fun, [state | args])
  end
end
