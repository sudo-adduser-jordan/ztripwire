defmodule ZtripwireWeb.DashboardLive do
  use ZtripwireWeb, :live_view

  alias Ztripwire.Accounts
  alias Ztripwire.Data
  alias Ztripwire.Demo
  alias Ztripwire.ESI
  alias Ztripwire.Layouts
  alias Ztripwire.Mapping
  alias Ztripwire.Masks
  alias Ztripwire.Settings
  alias Ztripwire.Signatures, as: SigParser
  alias Ztripwire.Systems
  alias Ztripwire.Tracking
  alias Ztripwire.Wormholes

  import ZtripwireWeb.FormHelpers, only: [changeset_errors: 1, changeset_message: 1, parse_id: 1]
  import ZtripwireWeb.PresenceHelpers, only: [tracked?: 1]

  @demo_character_eve_id Ztripwire.Demo.character_eve_id()
  @topbar_refresh_ms 60_000
  @chart_refresh_ms 60_000
  @chart_ranges ~w(24h 48h week)
  @chart_views ~w(graph feed)
  @settings_tabs ~w(account map widgets layouts themes admin)
  @max_paste_bytes 200_000
  @undo_depth 50
  @widgets Ztripwire.Layouts.visibility_keys()

  @map_toggles %{
    "toggle-row-guides" => :show_row_guides,
    "toggle-row-counts" => :show_row_counts,
    "toggle-jump-lines" => :show_jump_lines,
    "toggle-line-glow" => :show_line_glow,
    "toggle-node-badges" => :show_node_badges
  }

  @impl true
  def mount(_params, session, socket) do
    socket =
      assign(socket,
        kill_stream: [],
        maps: [],
        collapsed_by_map: %{},
        favorite_leaves: [],
        selected_system_id: nil,
        selected_solar_system_id: nil,
        selected_system_name: nil,
        demo_state: nil
      )

    case session_character(session) do
      {:ok, character} ->
        case provision(socket, character, session) do
          {:ok, socket} ->
            {:ok, socket |> track_viewer() |> ensure_character_pollers()}

          {:error, socket} ->
            {:ok, socket}
        end

      :expired ->
        {:ok,
         socket
         |> put_flash(:error, "Session expired, log in again")
         |> redirect(to: "/")}

      :anonymous ->
        {:ok, socket |> mount_demo()}
    end
  end

  @impl true
  def terminate(_reason, socket) do
    if socket.assigns[:viewer_tracked?] do
      socket.assigns[:characters]
      |> List.wrap()
      |> Enum.each(&Tracking.remove_viewer/1)
    end

    :ok
  end

  defp session_character(session) do
    case ZtripwireWeb.SessionUser.get(session) do
      %{id: eve_id} ->
        case Accounts.get_character_by_eve_id(eve_id) do
          nil -> :expired
          character -> {:ok, character}
        end

      nil ->
        :anonymous
    end
  end

  defp ensure_character_pollers(%{assigns: %{demo?: true}} = socket), do: socket

  defp ensure_character_pollers(socket) do
    socket.assigns[:characters]
    |> List.wrap()
    |> Enum.reject(&(&1.eve_id == @demo_character_eve_id))
    |> Enum.reject(&is_nil(&1.refresh_token))
    |> Enum.each(&Tracking.ensure_poller/1)

    socket
  end

  defp track_viewer(%{assigns: %{demo?: true}} = socket), do: socket

  defp track_viewer(socket) do
    if connected?(socket) do
      target = viewer_target(socket)

      socket.assigns[:characters]
      |> tracked_characters()
      |> Enum.reject(&is_nil(&1.refresh_token))
      |> Enum.each(&Tracking.add_viewer(&1, self(), target))

      assign(socket, :viewer_tracked?, true)
    else
      socket
    end
  end

  defp update_viewer_targets(%{assigns: %{viewer_tracked?: true}} = socket) do
    target = viewer_target(socket)

    socket.assigns[:characters]
    |> tracked_characters()
    |> Enum.reject(&is_nil(&1.refresh_token))
    |> Enum.each(&Tracking.set_viewer_target(&1, target))

    socket
  end

  defp update_viewer_targets(socket), do: socket

  defp viewer_target(%{assigns: %{mask: %{id: mask_id}, map: %{id: map_id}}}),
    do: %{mask_id: mask_id, map_id: map_id}

  defp viewer_target(_socket), do: nil

  defp refresh_occupants(socket) do
    presences = socket.assigns[:presences] || %{}

    occupants =
      case socket.assigns[:map] do
        nil ->
          []

        map ->
          occupants =
            Data.occupants(data(socket), map.mask_id, socket.assigns[:mask])
            |> Enum.filter(&mask_member?(&1, socket.assigns[:mask]))

          occupants =
            if demo?(socket),
              do: occupants,
              else: Enum.filter(occupants, &active_occupant?(&1, socket, map))

          occupants =
            occupants
            |> Kernel.++(view_only_occupants(socket, map, occupants))
            |> Enum.map(&put_ship_type_name(&1, presences))

          occupants
      end

    socket = assign(socket, :occupants, occupants)

    maybe_refresh_known_space(socket)
  end

  defp maybe_refresh_known_space(socket) do
    if socket.assigns[:show_all] == true and not is_nil(socket.assigns[:map]) do
      current = MapSet.new(socket.assigns[:systems] || [], & &1.id)
      systems = chain_systems(socket, socket.assigns[:map])

      if MapSet.new(systems, & &1.id) == current do
        socket
      else
        apply_tree_layout(socket, socket.assigns[:map_layout] || "top")
      end
    else
      socket
    end
  end

  defp view_only_occupants(socket, map, occupants) do
    if socket.assigns[:show_all] do
      system_ids =
        data(socket)
        |> Data.list_systems(map.mask_id)
        |> Map.new(&{&1.solar_system_id, &1.id})

      occupied_eve_ids = MapSet.new(occupants, & &1.eve_id)

      socket.assigns[:characters]
      |> List.wrap()
      |> Enum.flat_map(fn character ->
        with true <- Map.get(character, :tracked, true) != false,
             true <- Map.get(character, :character_on_chain, true) != false,
             solar when is_integer(solar) <- character_solar(socket.assigns, character),
             false <- MapSet.member?(occupied_eve_ids, character.eve_id) do
          presence = character_presence(socket.assigns, character)
          ship? = Map.get(character, :ship_on_chain, true) != false

          occupant = %{
            character_name: character.name,
            eve_id: character.eve_id,
            corporation_id: character.corporation_id,
            alliance_id: character.alliance_id,
            solar_system_id: solar,
            system_id: Map.get(system_ids, solar, -solar),
            system_name: character_system_name(socket.assigns, character, solar),
            ship_name: if(ship?, do: presence[:ship_name]),
            ship_type_id: if(ship?, do: presence[:ship_type_id])
          }

          if occupant_visible?(occupant, socket, map), do: [occupant], else: []
        else
          _ -> []
        end
      end)
    else
      []
    end
  end

  defp occupant_visible?(occupant, %{assigns: %{demo?: true}} = socket, _map) do
    mask_member?(occupant, socket.assigns[:mask])
  end

  defp occupant_visible?(occupant, socket, map) do
    mask_member?(occupant, socket.assigns[:mask]) and active_occupant?(occupant, socket, map)
  end

  defp character_presence(assigns, character) do
    case Tracking.presence(character.eve_id) do
      %{} = presence when map_size(presence) > 0 -> presence
      _ -> Map.get(assigns[:presences] || %{}, character.eve_id, %{})
    end
  end

  defp character_system_name(assigns, character, solar) do
    location = Map.get(assigns[:known_space_locations] || %{}, character.eve_id, %{})
    presence = character_presence(assigns, character)

    location[:system_name] || presence[:system_name] || Systems.name_for(solar) ||
      "System #{solar}"
  end

  defp put_ship_type_name(occupant, presences) do
    case Map.get(presences, occupant.eve_id) do
      %{ship_type_name: name} when is_binary(name) and name != "" ->
        Map.put(occupant, :ship_type_name, name)

      _ ->
        occupant
    end
  end

  defp mask_member?(occupant, %{kind: "corporation", eve_owner_id: corp_id})
       when is_integer(corp_id),
       do: occupant.corporation_id == corp_id

  defp mask_member?(occupant, %{kind: "alliance", eve_owner_id: alliance_id})
       when is_integer(alliance_id),
       do: occupant.alliance_id == alliance_id

  defp mask_member?(_occupant, _mask), do: true

  defp active_occupant?(occupant, socket, map) do
    active_on_mask?(occupant, map.mask_id) and
      (shared_mask?(socket.assigns[:mask]) or
         session_character?(socket.assigns[:characters], occupant.eve_id))
  end

  defp active_on_mask?(occupant, mask_id) do
    occupant.eve_id
    |> Tracking.targets()
    |> Enum.any?(&(target_mask_id(&1) == mask_id))
  end

  defp target_mask_id(%{mask_id: id}), do: id
  defp target_mask_id(%{"mask_id" => id}), do: id
  defp target_mask_id(_target), do: nil

  defp shared_mask?(%{kind: kind}) when kind in ["corporation", "alliance", "custom", "public"],
    do: true

  defp shared_mask?(_mask), do: false

  defp session_character?(characters, eve_id) do
    Enum.any?(List.wrap(characters), &(&1.eve_id == eve_id))
  end

  defp demo_mask_members(%{demo?: true, demo_state: state}) do
    state.members
  end

  defp demo_mask_members(_assigns), do: nil

  defp demo_account_stats(%{demo?: true, demo_state: state}),
    do: Demo.account_statistics(state)

  defp demo_account_stats(_assigns), do: nil

  defp data(%{assigns: %{demo?: true, demo_state: state}}), do: state
  defp data(_socket), do: :db

  defp put_data(socket, :db), do: socket
  defp put_data(socket, %Ztripwire.Demo.State{} = state), do: assign(socket, :demo_state, state)

  defp refresh_demo_account(socket, %Ztripwire.Demo.State{} = state) do
    admin_masks = Demo.list_admin_masks(state)
    masks = Demo.list_masks_for_characters(state)

    socket =
      socket
      |> put_data(state)
      |> assign(:characters, Demo.characters(state))
      |> assign(:character, state.character)
      |> assign(:masks, masks)
      |> assign(:admin_masks, admin_masks)
      |> assign(
        :mask_corporations,
        Demo.mask_corporations_for_masks(state, Enum.map(admin_masks, & &1.id))
      )
      |> assign(:corporations, Demo.corporations(state))
      |> assign_demo_presence()
      |> refresh_occupants()

    if socket.assigns[:mask] && Enum.any?(masks, &(&1.id == socket.assigns.mask.id)) do
      socket
    else
      case masks do
        [mask | _] ->
          {:noreply, socket} = switch_to_mask(socket, mask.id)
          socket

        [] ->
          socket
      end
    end
  end

  defp assign_demo_presence(socket) do
    state = socket.assigns.demo_state
    presences = Demo.presences(state)
    current = socket.assigns.character
    presence = current && Map.get(presences, current.eve_id, %{})

    known_space_locations =
      state
      |> Demo.characters()
      |> Enum.reduce(%{}, fn character, acc ->
        location = Map.get(state.locations, character.eve_id, %{})

        case location[:solar_system_id] do
          solar when is_integer(solar) ->
            Map.put(acc, character.eve_id, %{
              solar_system_id: solar,
              system_name: location[:system_name]
            })

          _ ->
            acc
        end
      end)

    socket
    |> assign(:presences, presences)
    |> assign(:known_space_locations, known_space_locations)
    |> assign(:current_system_name, presence[:system_name])
    |> assign(:character_online, presence[:online])
    |> assign(:tq_online, true)
    |> assign(:tq_players, Demo.topbar_players())
    |> assign(:topbar_now, DateTime.utc_now())
  end

  defp refresh_demo_presence(%{assigns: %{demo?: true}} = socket),
    do: assign_demo_presence(socket)

  defp refresh_demo_presence(socket), do: socket

  defp mount_demo(socket) do
    state = Demo.fixture()
    characters = Demo.characters(state)
    character = state.character || List.first(characters)
    mask = Demo.default_mask(state)
    map = state |> Demo.list_maps_for_mask(mask.id) |> List.first()
    settings = Demo.settings_assigns(state)
    admin_masks = Demo.list_admin_masks(state)
    branding = Demo.branding(state)

    socket =
      socket
      |> assign(:demo?, true)
      |> assign(:demo_state, state)
      |> assign(:current_user, nil)
      |> assign(:character, character)
      |> assign(:characters, characters)
      |> assign(:mask, mask)
      |> assign(:masks, Demo.list_masks_for_characters(state))
      |> assign(:admin_masks, admin_masks)
      |> assign(
        :mask_corporations,
        Demo.mask_corporations_for_masks(state, Enum.map(admin_masks, & &1.id))
      )
      |> assign(:corporations, Demo.corporations(state))
      |> assign(:new_mask_open, false)
      |> assign(:mask_errors, [])
      |> assign(:map, map)
      |> assign(:maps, Demo.list_maps_for_mask(state, mask.id))
      |> assign_topbar_defaults()
      |> assign(settings)
      |> assign(
        :thera_entries,
        if(settings.include_thera, do: Ztripwire.Demo.EVEScout.entries(), else: [])
      )
      |> ensure_favorites()
      |> assign_layouts()

    socket = reconcile_chain(socket, map)

    socket
    |> assign(:systems, chain_systems(socket, map))
    |> assign(:connections, Demo.list_connections_with_endpoints(state, map.mask_id))
    |> assign_demo_presence()
    |> refresh_occupants()
    |> apply_tree_layout(settings.map_layout)
    |> assign_blank_view()
    |> assign(:claim_admin?, false)
    |> assign(:claim_admin_modal?, false)
    |> assign(:branding, branding)
    |> assign(:page_title, if(branding, do: branding.name, else: "zTripwire"))
    |> push_favicon()
    |> assign(:sso_configured?, Ztripwire.SSO.configured?())
    |> schedule_topbar_load()
    |> schedule_chart_refresh()
  end

  @impl true
  def handle_params(params, _url, socket) do
    system_name = Map.get(params, "system_name") || Map.get(params, "system")
    systems = socket.assigns[:systems] || []

    cond do
      system_name ->
        case Enum.find(
               systems,
               &(&1.id > 0 and String.downcase(&1.name) == String.downcase(system_name))
             ) do
          %{id: id} ->
            socket = expand_hidden_selection(socket, id)

            if socket.assigns[:selected_system_id] == id do
              {:noreply, socket}
            else
              {:noreply, select_system(socket, id)}
            end

          nil ->
            select_named_offchain(socket, system_name, systems)
        end

      systems != [] ->
        if socket.assigns[:selected_system_id] do
          {:noreply, socket}
        else
          case preferred_system(systems) do
            %{id: id} -> {:noreply, select_system(socket, id)}
            nil -> {:noreply, socket}
          end
        end

      true ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_info(:load_thera, %{assigns: %{include_thera: true, map: map}} = socket)
      when not is_nil(map) do
    pid = self()
    map_id = map.id

    Task.start(fn ->
      send(pid, {:thera_loaded, map_id, Ztripwire.EVEScout.signatures()})
    end)

    {:noreply, socket}
  end

  def handle_info(:load_thera, socket), do: {:noreply, socket}

  def handle_info({:thera_loaded, map_id, result}, socket) do
    active? =
      socket.assigns[:include_thera] and
        match?(%{id: ^map_id}, socket.assigns[:map])

    if active? do
      socket =
        case result do
          {:ok, entries} -> assign(socket, :thera_entries, entries)
          _ -> assign(socket, :thera_entries, [])
        end

      {:noreply, apply_tree_layout(socket, socket.assigns.map_layout || "top")}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:map_updated, mask_id}, %{assigns: %{map: map}} = socket)
      when not is_nil(map) and mask_id == map.mask_id do
    {:noreply,
     socket
     |> apply_tree_layout(socket.assigns.map_layout || "top")}
  end

  def handle_info({:select_system, system_id}, socket) do
    {:noreply, select_system_and_patch(socket, system_id)}
  end

  def handle_info({:toggle_collapse, system_id}, socket) do
    {:noreply, toggle_collapse(socket, system_id)}
  end

  def handle_info({:select_gate_system, solar_system_id}, socket) do
    {:noreply, select_gate_system(socket, solar_system_id)}
  end

  def handle_info({:select_solar_system, solar_system_id}, socket) do
    {:noreply, select_gate_system(socket, solar_system_id)}
  end

  def handle_info(:promote_chart_system, socket) do
    case promote_chart_system(socket) do
      {:ok, system, socket} ->
        {:noreply, put_flash(socket, :info, "#{system.name} added to the chain")}

      {:error, message, socket} ->
        {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_info({:open_node_signature, system_id, signature_id}, socket) do
    system = Enum.find(socket.assigns[:systems] || [], &(&1.id == system_id))
    signature = signature_id && Data.get_signature(data(socket), signature_id)
    signature_system = signature && Data.get_system(data(socket), signature.map_system_id)

    with %{} <- system,
         true <- signature_allowed?(socket, signature_system) do
      cond do
        system.unknown ->
          {:noreply, open_unknown_signature(socket, system, signature_id)}

        socket.assigns[:map_locked] ->
          {:noreply,
           socket |> select_system_and_patch(system_id) |> put_flash(:error, "Map is locked")}

        true ->
          target = signature_system || system
          socket = select_system_and_patch(socket, target.id)

          socket =
            case signature do
              %{} = signature -> open_signature_edit(socket, signature, target)
              _ -> open_signature_add(socket)
            end

          {:noreply, socket}
      end
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_info(:toggle_favorite, socket) do
    {:noreply, toggle_favorite(socket)}
  end

  def handle_info({:comments_updated, system_id}, socket) do
    socket =
      if socket.assigns.selected_system_id == system_id do
        assign(socket, :comments, Data.list_comments(data(socket), system_id))
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_info({:toggle_note_sticky, id}, socket) do
    case Data.get_comment(data(socket), id) do
      %{map_system_id: system_id} = comment
      when system_id == socket.assigns.selected_system_id ->
        case Data.update_comment(
               data(socket),
               comment,
               %{sticky: !Map.get(comment, :sticky, false)},
               socket.assigns.character
             ) do
          {{:ok, _}, data} ->
            socket = put_data(socket, data)

            comments =
              case socket.assigns.selected_system_id do
                nil -> socket.assigns.comments
                system_id -> Data.list_comments(data(socket), system_id)
              end

            {:noreply, assign(socket, :comments, comments)}

          {{:error, _}, _data} ->
            {:noreply, put_flash(socket, :error, "Could not update note")}
        end

      _ ->
        {:noreply, socket}
    end
  end

  def handle_info({:set_destination, solar_system_id}, %{assigns: %{demo?: true}} = socket)
      when is_integer(solar_system_id) do
    {:noreply, put_flash(socket, :info, "Autopilot destination set (demo)")}
  end

  def handle_info({:set_destination, solar_system_id}, socket)
      when is_integer(solar_system_id) and solar_system_id >= 31_000_000 do
    {:noreply, put_flash(socket, :error, "Autopilot is available for k-space systems only")}
  end

  def handle_info({:set_destination, solar_system_id}, socket) do
    case socket.assigns[:character] do
      %{refresh_token: token} = character when not is_nil(token) ->
        with {:ok, access} <- Ztripwire.ESI.valid_access_token(character),
             {:ok, _} <-
               Ztripwire.ESI.set_waypoint(character.eve_id, solar_system_id, access, character) do
          {:noreply, put_flash(socket, :info, "Autopilot destination set")}
        else
          _ -> {:noreply, put_flash(socket, :error, "Could not set the destination")}
        end

      _ ->
        {:noreply, put_flash(socket, :error, "EVE SSO is required for autopilot")}
    end
  end

  def handle_info({:open_window, solar_system_id}, %{assigns: %{demo?: true}} = socket)
      when is_integer(solar_system_id) do
    {:noreply, put_flash(socket, :info, "Opened in the EVE client (demo)")}
  end

  def handle_info({:open_window, solar_system_id}, socket) do
    case socket.assigns[:character] do
      %{refresh_token: token} = character when not is_nil(token) ->
        with {:ok, access} <- Ztripwire.ESI.valid_access_token(character),
             {:ok, _} <-
               Ztripwire.ESI.open_window(character.eve_id, solar_system_id, access, character) do
          {:noreply, put_flash(socket, :info, "Opened in the EVE client")}
        else
          _ -> {:noreply, put_flash(socket, :error, "Could not open the system")}
        end

      _ ->
        {:noreply, put_flash(socket, :error, "EVE SSO is required to open the client")}
    end
  end

  def handle_info({:delete_selected, ids}, socket) do
    case selected_system(socket) do
      nil ->
        {:noreply, put_flash(socket, :error, "Select a system first")}

      system ->
        selected = MapSet.new(ids)

        signatures =
          data(socket)
          |> Data.list_signatures(system.id)
          |> Enum.filter(&MapSet.member?(selected, to_string(&1.id)))

        {deleted, socket} =
          Enum.reduce(signatures, {[], socket}, fn signature, {deleted, socket} ->
            case Data.delete_signature(data(socket), signature, socket.assigns.character) do
              {{:ok, removed}, data} ->
                {[removed | deleted], put_data(socket, data)}

              {{:error, _}, data} ->
                {deleted, put_data(socket, data)}
            end
          end)

        {{dropped, linked, hidden}, data} =
          Data.sync_map_after_signature_change(data(socket), system, deleted)

        socket = put_data(socket, data)

        ops = Enum.map(deleted, &{:delete, signature_history_attrs(&1)})

        {:noreply,
         socket
         |> push_signature_history(system.id, {:batch, ops})
         |> reload_map_from_sync(dropped, linked, hidden)
         |> reload_signatures()
         |> put_flash(:info, deleted_flash(deleted))}
    end
  end

  def handle_info(:toggle_automapper, socket) do
    tracked = tracked_characters(socket)

    if tracked == [] do
      {:noreply, socket}
    else
      enabled? = not Enum.all?(tracked, &automapper_on?/1)

      {updates, data} =
        Enum.reduce(tracked, {%{}, data(socket)}, fn character, {updates, data} ->
          case Data.update_character(data, character.id, fn _ -> %{automapper: enabled?} end) do
            {{:ok, updated}, data} -> {Map.put(updates, updated.id, updated), data}
            {{:error, _}, data} -> {updates, data}
          end
        end)

      if map_size(updates) == 0 do
        {:noreply, put_flash(socket, :error, "Character not found")}
      else
        characters = Enum.map(socket.assigns.characters, &Map.get(updates, &1.id, &1))

        character =
          case socket.assigns[:character] do
            %{id: id} -> Map.get(updates, id, socket.assigns.character)
            _ -> socket.assigns.character
          end

        {:noreply,
         socket
         |> put_data(data)
         |> assign(:character, character)
         |> assign(:characters, characters)
         |> put_flash(:info, automapper_flash(enabled?, map_size(updates)))}
      end
    end
  end

  def handle_info({:demo_comment_create, system_id, body}, socket) do
    case Data.get_system(data(socket), system_id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Select a system first")}

      system ->
        case Data.create_comment(data(socket), system, %{body: body}, socket.assigns.character) do
          {{:ok, _}, data} ->
            {:noreply,
             socket
             |> put_data(data)
             |> assign(:comments, Data.list_comments(data(socket), system_id))}

          {{:error, changeset}, data} ->
            {:noreply, socket |> put_data(data) |> flash_changeset_errors(changeset)}
        end
    end
  end

  def handle_info({:demo_comment_update, id, body}, socket) do
    case Data.get_comment(data(socket), id) do
      nil ->
        {:noreply, socket}

      comment ->
        case Data.update_comment(data(socket), comment, %{body: body}, socket.assigns.character) do
          {{:ok, updated}, data} ->
            {:noreply,
             socket
             |> put_data(data)
             |> assign(:comments, Data.list_comments(data(socket), updated.map_system_id))}

          {{:error, changeset}, data} ->
            {:noreply, socket |> put_data(data) |> flash_changeset_errors(changeset)}
        end
    end
  end

  def handle_info({:demo_comment_delete, id}, socket) do
    case Data.get_comment(data(socket), id) do
      nil ->
        {:noreply, socket}

      comment ->
        {{:ok, _}, data} = Data.delete_comment(data(socket), comment, socket.assigns.character)

        {:noreply,
         socket
         |> put_data(data)
         |> assign(:comments, Data.list_comments(data(socket), comment.map_system_id))}
    end
  end

  def handle_info({:system_changed, %{character: name, system: system}}, socket) do
    current_name = socket.assigns.character && socket.assigns.character.name

    socket =
      if current_name == name do
        assign(socket, :current_system_name, system.name)
      else
        socket
      end

    {:noreply, refresh_occupants(socket)}
  end

  def handle_info(:load_topbar, %{assigns: %{demo?: true}} = socket) do
    schedule_topbar_refresh()
    {:noreply, socket |> assign_demo_presence() |> refresh_occupants()}
  end

  def handle_info(:load_topbar, socket) do
    schedule_topbar_refresh()
    {:noreply, socket |> request_topbar_data() |> refresh_occupants()}
  end

  def handle_info(:refresh_topbar, %{assigns: %{demo?: true}} = socket) do
    schedule_topbar_refresh()
    {:noreply, socket |> assign_demo_presence() |> refresh_occupants()}
  end

  def handle_info(:refresh_topbar, socket) do
    schedule_topbar_refresh()
    {:noreply, socket |> request_topbar_data() |> refresh_occupants()}
  end

  def handle_info({:topbar_loaded, eve_id, data}, socket) do
    current_eve_id = socket.assigns.character && socket.assigns.character.eve_id

    if eve_id == current_eve_id do
      previous_locations = socket.assigns[:known_space_locations] || %{}
      locations = Map.get(data, :known_space_locations, %{})

      socket =
        socket
        |> assign(:tq_online, data.tq_online)
        |> assign(:tq_players, data.tq_players)
        |> assign(
          :current_system_name,
          data.current_system_name || socket.assigns.current_system_name
        )
        |> assign(:character_online, data.character_online)
        |> assign(:presences, data.presences)
        |> assign(:known_space_locations, locations)
        |> assign(:topbar_now, data.now)

      socket =
        if socket.assigns[:show_all] and locations != previous_locations and socket.assigns[:map] do
          apply_tree_layout(socket, socket.assigns.map_layout || "top")
        else
          socket
        end

      {:noreply, refresh_occupants(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:system_info_loaded, solar_system_id, info}, socket) do
    if chart_solar(socket.assigns[:chart_system]) == solar_system_id do
      {:noreply, assign(socket, :system_info, info_to_assign(info))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:chart_data_loaded, solar_system_id, range, data}, socket) do
    if chart_solar(socket.assigns[:chart_system]) == solar_system_id and
         socket.assigns.chart_range == range do
      {:noreply,
       socket
       |> assign(:chart_data, data)
       |> push_event(
         "system-chart-data",
         chart_payload(
           data,
           socket.assigns[:chart_hidden] || MapSet.new(),
           chart_series(socket.assigns[:chart_system])
         )
       )}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:kill_stream_loaded, solar_system_id, kills}, socket) do
    if chart_solar(socket.assigns[:chart_system]) == solar_system_id do
      {:noreply, assign(socket, :kill_stream, kills)}
    else
      {:noreply, socket}
    end
  end

  def handle_info(:refresh_chart, socket) do
    schedule_chart_refresh()

    if connected?(socket) && socket.assigns[:chart_system] do
      {:noreply, reload_chart_view(socket, chart_view(socket))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:new_map}, socket), do: handle_event("new-map", %{}, socket)

  def handle_info({:switch_map, map_id}, socket),
    do: handle_event("switch-map", %{"id" => to_string(map_id)}, socket)

  def handle_info({:map_layout, layout}, socket),
    do: handle_event("map-layout", %{"layout" => layout}, socket)

  def handle_info({:signature_sort, %{column: column, dir: dir}}, socket) do
    {:noreply,
     put_settings(socket, %{
       signature_sort_column: column,
       signature_sort_dir: Atom.to_string(dir)
     })}
  end

  def handle_info({:signature_columns, order}, socket) do
    {:noreply, put_settings(socket, %{signature_columns: order})}
  end

  def handle_info(:toggle_map_lock, socket),
    do: handle_event("toggle-map-lock", %{}, socket)

  def handle_info(:show_favorites, socket),
    do: handle_event("show-favorites", %{}, socket)

  def handle_info(:open_map_modal, socket),
    do: handle_event("open-map-modal", %{}, socket)

  def handle_info(_message, socket), do: {:noreply, socket}

  defp signature_allowed?(_socket, nil), do: true

  defp signature_allowed?(socket, %{mask_id: mask_id}) do
    case socket.assigns[:map] do
      %{mask_id: current} -> mask_id == current
      _ -> false
    end
  end

  defp paste_signatures(socket, text) do
    case SigParser.parse_paste(text) do
      [] ->
        {:noreply,
         socket
         |> assign(:stale_ids, [])
         |> assign(:stale_system_id, nil)
         |> put_flash(:error, "No signatures recognized — bad input")}

      entries ->
        promoted? = is_nil(socket.assigns.selected_system_id)

        case ensure_signature_system(socket) do
          {:ok, system, socket} ->
            before = Data.list_signatures(data(socket), system.id)

            before_ids =
              before
              |> Enum.reject(&(&1.site_type == "gate"))
              |> MapSet.new(& &1.sig_id)

            pasted_ids = entries |> Enum.map(& &1.sig_id) |> MapSet.new()

            {{added, updated}, data} =
              Data.upsert_signatures(data(socket), system, entries, socket.assigns.character)

            socket =
              socket
              |> put_data(data)
              |> link_tripwire_wormholes(system, entries)

            {{dropped, linked, hidden}, data} =
              Data.sync_map_after_signature_change(data(socket), system, [])

            socket = put_data(socket, data)

            socket =
              push_signature_history(
                socket,
                system.id,
                {:batch,
                 signature_diff_ops(before, Data.list_signatures(data(socket), system.id))}
              )

            missing = before_ids |> MapSet.difference(pasted_ids) |> Enum.sort()

            socket =
              if missing == [] do
                socket |> assign(:stale_ids, []) |> assign(:stale_system_id, nil)
              else
                socket |> assign(:stale_ids, missing) |> assign(:stale_system_id, system.id)
              end

            {:noreply,
             socket
             |> reload_map()
             |> reload_map_from_sync(dropped, linked, hidden)
             |> reload_signatures()
             |> maybe_match_flash(added, updated)
             |> maybe_promotion_flash(promoted?, system)}

          {:error, message, socket} ->
            {:noreply,
             socket
             |> assign(:stale_ids, [])
             |> assign(:stale_system_id, nil)
             |> put_flash(:error, message)}
        end
    end
  end

  defp link_tripwire_wormholes(socket, system, entries) do
    {socket, linked?} =
      entries
      |> Enum.filter(&(&1.source == :tripwire and &1.category == :wormhole))
      |> Enum.reduce({socket, false}, fn entry, {socket, linked?} ->
        {socket, entry_linked?} = link_tripwire_wormhole(socket, system, entry)
        {socket, linked? or entry_linked?}
      end)

    if linked? do
      apply_tree_layout(socket, socket.assigns.map_layout || "top")
    else
      socket
    end
  end

  defp link_tripwire_wormhole(socket, system, entry) do
    with name when is_binary(name) and name != "" <- entry.leads_to,
         %{solar_system_id: solar, name: target_name} <- Systems.Catalog.find(name),
         true <- is_integer(solar) and solar != system.solar_system_id do
      case Data.ensure_chain_system(
             data(socket),
             socket.assigns.map,
             %{solar_system_id: solar, name: target_name}
           ) do
        {{:ok, target, _created?}, data} ->
          socket = put_data(socket, data)

          connection_attrs = %{
            hole_type: entry.wormhole_type,
            mass_status: entry.mass_status || "stable",
            time_status: entry.time_status || "stable",
            source: "tripwire"
          }

          case Data.upsert_connection(
                 data(socket),
                 socket.assigns.map.mask_id,
                 system.id,
                 target.id,
                 connection_attrs
               ) do
            {{:ok, _connection, _created?}, data} ->
              socket =
                socket
                |> put_data(data)
                |> ensure_pasted_wormhole_side(system, entry.sig_id, target)

              {socket, true}

            {_error, data} ->
              {put_data(socket, data), false}
          end

        {_error, data} ->
          {put_data(socket, data), false}
      end
    else
      _ -> {socket, false}
    end
  end

  defp switch_to_mask(socket, mask_id) do
    case Enum.find(socket.assigns.masks, &(&1.id == mask_id)) do
      nil ->
        {:noreply, put_flash(socket, :error, "Mask not found")}

      mask ->
        {map, socket} = map_for_mask(socket, mask)
        socket = resubscribe_mask(socket, map.mask_id)

        {:noreply,
         socket
         |> assign(:mask, mask)
         |> assign(:map, map)
         |> assign(:maps, Data.list_maps_for_mask(data(socket), mask.id))
         |> assign(:systems, chain_systems(socket, map))
         |> assign(:connections, Data.list_connections_with_endpoints(data(socket), map.mask_id))
         |> refresh_map_favorites()
         |> apply_tree_layout_with_home(socket.assigns[:map_layout] || "top", map)
         |> assign(:selected_system_id, nil)
         |> assign(:selected_solar_system_id, nil)
         |> assign(:selected_system_name, nil)
         |> assign(:chart_system, nil)
         |> assign(:system_suggestions, [])
         |> assign(:signatures, [])
         |> assign(:comments, [])
         |> assign(:undo, %{})
         |> assign(:redo, %{})
         |> patch_to_preferred(chain_systems(socket, map))
         |> update_viewer_targets()
         |> refresh_occupants()
         |> reset_view_pan(map)
         |> maybe_push_mask_switch(mask)}
    end
  end

  defp resubscribe_mask(%{assigns: %{demo?: true}} = socket, _mask_id), do: socket

  defp resubscribe_mask(socket, mask_id) do
    Phoenix.PubSub.unsubscribe(
      Ztripwire.PubSub,
      Ztripwire.Tracking.mask_topic(socket.assigns.map.mask_id)
    )

    Phoenix.PubSub.subscribe(Ztripwire.PubSub, Ztripwire.Tracking.mask_topic(mask_id))
    socket
  end

  defp maybe_push_mask_switch(%{assigns: %{demo?: true}} = socket, _mask), do: socket

  defp maybe_push_mask_switch(socket, mask),
    do: push_event(socket, "mask-switched", %{mask_id: mask.id})

  defp switch_to_map(socket, nil), do: {:noreply, put_flash(socket, :error, "Map not found")}

  defp switch_to_map(socket, map_id) do
    case Data.get_map(data(socket), map_id) do
      %{mask_id: mask_id} = map when mask_id == socket.assigns.mask.id ->
        {:noreply, assign_active_map(socket, map)}

      _ ->
        {:noreply, put_flash(socket, :error, "Map not found")}
    end
  end

  defp reset_view_pan(socket, map) do
    zoom = map_zoom(socket)
    {x, y} = Mapping.home_center(pan_systems(socket), map, zoom)
    push_event(socket, "reset-pan", %{x: x, y: y, zoom: zoom, force: true})
  end

  @impl true
  def handle_event("toggle-settings", _params, socket) do
    {:noreply, update(socket, :settings_open, &(!&1))}
  end

  def handle_event("toggle-grid-lock", _params, socket) do
    {:noreply, put_setting(socket, :grid_locked, !socket.assigns.grid_locked)}
  end

  def handle_event("toggle-widget", %{"widget" => widget}, socket) do
    case @widgets do
      %{^widget => key} ->
        socket =
          socket
          |> put_setting(key, !socket.assigns[key])
          |> clear_active_layout()

        {:noreply, socket}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("apply-layout", %{"id" => id}, socket) do
    case Data.get_layout(data(socket), socket.assigns.character, id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Layout not found")}

      layout ->
        socket = save_arrangement(socket, layout.widgets, layout.id)

        socket =
          socket
          |> assign(:active_layout, layout.id)
          |> assign_widget_layout(layout.widgets)
          |> push_event("layout-apply", %{widgets: layout.widgets})

        {:noreply, put_flash(socket, :info, "Applied #{layout.name}")}
    end
  end

  def handle_event("apply-layout", _params, socket), do: {:noreply, socket}

  def handle_event("save-layout", %{"name" => name}, socket) do
    name = name |> to_string() |> String.trim()

    if name == "" do
      {:noreply, assign(socket, :layout_errors, ["Layout name is required"])}
    else
      socket = socket |> assign(:layout_name, name) |> assign(:layout_errors, [])
      {:noreply, push_event(socket, "layout-capture", %{})}
    end
  end

  def handle_event("save-layout", _params, socket) do
    {:noreply, assign(socket, :layout_errors, ["Layout name is required"])}
  end

  def handle_event("layout-captured", %{"widgets" => widgets}, socket) do
    widgets = Layouts.with_visibility(widgets, socket.assigns)

    case Data.save_layout(
           data(socket),
           socket.assigns.character,
           socket.assigns[:layout_name],
           widgets
         ) do
      {{:ok, layout}, data} ->
        socket =
          socket
          |> put_data(data)
          |> save_arrangement(widgets, "saved:#{layout.id}")
          |> assign(:layouts, Data.list_layouts(data, socket.assigns.character))
          |> assign(:active_layout, "saved:#{layout.id}")
          |> assign(:layout_name, "")
          |> assign(:layout_errors, [])

        {:noreply, put_flash(socket, :info, "Saved #{layout.name}")}

      {{:error, changeset}, data} ->
        {:noreply,
         socket
         |> put_data(data)
         |> assign(:layout_errors, changeset_errors(changeset))}
    end
  end

  def handle_event("layout-captured", _params, socket), do: {:noreply, socket}

  def handle_event("delete-layout", %{"id" => id}, socket) do
    case Data.delete_layout(data(socket), socket.assigns.character, id) do
      {{:ok, layout}, data} ->
        socket =
          socket
          |> put_data(data)
          |> assign(:layouts, Data.list_layouts(data, socket.assigns.character))

        if socket.assigns[:active_layout] == id do
          {_result, data} = Data.reset_arrangement(data, socket.assigns.character)
          widgets = Layouts.default_widgets()

          socket =
            socket
            |> put_data(data)
            |> assign(:active_layout, nil)
            |> assign_widget_layout(widgets)
            |> push_event("layout-apply", %{widgets: widgets})

          {:noreply, put_flash(socket, :info, "Removed #{layout.name}, back to Default")}
        else
          {:noreply, put_flash(socket, :info, "Removed #{layout.name}")}
        end

      {{:error, :core}, _data} ->
        {:noreply, put_flash(socket, :error, "Core layouts cannot be removed")}

      {{:error, _reason}, _data} ->
        {:noreply, put_flash(socket, :error, "Layout not found")}
    end
  end

  def handle_event("delete-layout", _params, socket), do: {:noreply, socket}

  def handle_event("layout-changed", params, socket) do
    socket = clear_active_layout(socket)

    case params do
      %{"widgets" => widgets} when is_map(widgets) ->
        widgets = Layouts.with_visibility(widgets, socket.assigns)
        socket = save_arrangement(socket, widgets, nil)
        {:noreply, assign_widget_positions(socket, widgets)}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("reset-layout", _params, socket) do
    widgets = Layouts.default_widgets()
    visibility = Map.new(@widgets, fn {_key, assign_key} -> {assign_key, true} end)

    case Data.reset_layout(data(socket), socket.assigns.character, visibility) do
      {{:ok, _}, data} ->
        put_data(socket, data)

      {{:error, changeset}, _data} ->
        Ztripwire.Log.error(%{
          event: "user_layout_update_failed",
          action: "reset",
          character_id: socket.assigns.character.id,
          error: Ztripwire.Log.error_from(changeset)
        })

        socket
    end
    |> then(fn socket ->
      socket =
        socket
        |> assign(:active_layout, nil)
        |> assign_widget_layout(widgets)
        |> push_event("layout-apply", %{widgets: widgets})

      {:noreply, put_flash(socket, :info, "Layout reset to Default")}
    end)
  end

  def handle_event("toggle-map-lock", _params, socket) do
    {:noreply, update(socket, :map_locked, &(!&1))}
  end

  def handle_event("toggle-collapse", %{"id" => id}, socket) do
    case Integer.parse(to_string(id)) do
      {system_id, ""} -> {:noreply, toggle_collapse(socket, system_id)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("expand-all", _params, socket) do
    {:noreply, put_collapsed_ids(socket, [])}
  end

  def handle_event("open-map-modal", _params, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      map = socket.assigns.map

      home =
        cond do
          map && map.home_name not in [nil, ""] -> map.home_name
          map && map.home_solar_system_id -> to_string(map.home_solar_system_id)
          true -> socket.assigns[:selected_system_name] || ""
        end

      {:noreply,
       socket
       |> assign(:map_modal_open, true)
       |> assign(:sig_modal_open, false)
       |> clear_sig_modal_target()
       |> assign(:map_errors, [])
       |> assign(:map_form, %{
         "name" => (map && map.name) || "",
         "home" => home || "",
         "include_thera" => socket.assigns.include_thera,
         "show_all" => socket.assigns.show_all
       })}
    end
  end

  def handle_event("close-map-modal", _params, socket) do
    {:noreply, assign(socket, :map_modal_open, false)}
  end

  def handle_event("save-map-settings", %{"map" => params}, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      {:noreply, save_map_settings(socket, params)}
    end
  end

  def handle_event("refresh-thera", _params, socket) do
    case socket.assigns[:map] do
      nil ->
        {:noreply, put_flash(socket, :error, "Open a map first")}

      map ->
        if socket.assigns[:include_thera] do
          socket = sync_thera_links(socket, map, true)
          socket = socket |> apply_tree_layout_with_home(socket.assigns.map_layout || "top", map)

          zoom = map_zoom(socket)
          {x, y} = Mapping.home_center(pan_systems(socket), map, zoom)

          {:noreply,
           socket
           |> assign(:maps, Data.list_maps_for_mask(data(socket), map.mask_id))
           |> push_event("reset-pan", %{x: x, y: y, zoom: zoom})}
        else
          {:noreply, put_flash(socket, :error, "Enable Include Thera chain first")}
        end
    end
  end

  def handle_event("show-favorites", _params, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      {:noreply, toggle_favorite_leaves(socket)}
    end
  end

  def handle_event("system-search-submit", %{"search" => search}, socket) do
    trimmed = String.trim(search || "")

    case Enum.find(socket.assigns.systems, fn s ->
           String.downcase(s.name) == String.downcase(trimmed)
         end) do
      %{id: id, name: name} ->
        {:noreply,
         socket
         |> expand_hidden_selection(id)
         |> select_system(id)
         |> push_patch(to: ~p"/#{name}")}

      nil ->
        case Systems.Catalog.find(trimmed) do
          %{name: name} ->
            {:noreply, push_system_patch(socket, name)}

          nil ->
            {:noreply,
             socket
             |> assign(:system_search, search || "")
             |> assign(:system_suggestions, suggest_systems(socket.assigns.systems, trimmed))
             |> put_flash(:error, "No system matching #{inspect(trimmed)}")}
        end
    end
  end

  def handle_event("system-search-pick", %{"name" => name}, socket) do
    {:noreply, push_system_patch(socket, name)}
  end

  def handle_event("system-search-pick", _params, socket), do: {:noreply, socket}

  def handle_event("system-search-change", %{"search" => search}, socket) do
    {:noreply,
     socket
     |> assign(:system_search, search || "")
     |> assign(:system_suggestions, suggest_systems(socket.assigns.systems, search || ""))}
  end

  def handle_event("settings-tab", %{"tab" => tab}, socket)
      when tab in @settings_tabs do
    case authorize_tab(socket, tab) do
      {:ok, socket} -> {:noreply, assign(socket, :settings_tab, tab)}
      {:error, socket} -> {:noreply, socket}
    end
  end

  def handle_event("settings-tab", _params, socket), do: {:noreply, socket}

  def handle_event("open-settings", %{"tab" => tab}, socket)
      when tab in @settings_tabs do
    case authorize_tab(socket, tab) do
      {:ok, socket} ->
        {:noreply, socket |> assign(:settings_open, true) |> assign(:settings_tab, tab)}

      {:error, socket} ->
        {:noreply, assign(socket, :settings_open, true)}
    end
  end

  def handle_event("open-settings", _params, socket), do: {:noreply, socket}

  def handle_event("open-claim-admin", _params, socket) do
    {:noreply, assign(socket, :claim_admin_modal?, true)}
  end

  def handle_event("claim-admin", _params, %{assigns: %{demo?: true}} = socket) do
    {:noreply, socket}
  end

  def handle_event("claim-admin", %{"code" => code}, socket) do
    with true <- socket.assigns[:claim_admin?],
         {:ok, character} <- Accounts.claim_admin(socket.assigns.character, code) do
      Ztripwire.Log.emit(:info, %{
        event: "admin_claimed",
        eve_id: character.eve_id,
        name: character.name
      })

      {:noreply,
       socket
       |> assign(:character, character)
       |> assign(:characters, replace_character(socket.assigns.characters, character))
       |> assign(:claim_admin?, false)
       |> assign(:claim_admin_modal?, false)
       |> assign_branding()
       |> put_flash(:info, "You are now an admin")}
    else
      {:error, :admin_exists} ->
        {:noreply, put_flash(socket, :error, "An admin already exists")}

      {:error, :invalid_code} ->
        {:noreply, put_flash(socket, :error, "That client secret is not valid")}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("claim-admin", _params, socket), do: {:noreply, socket}

  def handle_event("defer-claim-admin", _params, socket) do
    {:noreply, assign(socket, :claim_admin_modal?, false)}
  end

  def handle_event("add-character", _params, %{assigns: %{demo?: true}} = socket) do
    case Demo.add_character(data(socket)) do
      {{:ok, character}, state} ->
        socket = refresh_demo_account(socket, state)
        {:noreply, put_flash(socket, :info, "Added #{character.name} (demo)")}

      {{:error, _reason}, _state} ->
        {:noreply, put_flash(socket, :info, "Every demo character is already on the account")}
    end
  end

  def handle_event("add-character", _params, socket) do
    {:noreply, put_flash(socket, :error, "EVE SSO is not configured, demo mode is active")}
  end

  def handle_event("remove-character", %{"id" => id}, %{assigns: %{demo?: true}} = socket) do
    with {character_id, ""} <- Integer.parse(to_string(id)),
         {{:ok, character}, state} <- Demo.remove_character(data(socket), character_id) do
      if state.characters == [] do
        {:noreply, push_navigate(socket, to: ~p"/dashboard")}
      else
        {:noreply,
         socket
         |> refresh_demo_account(state)
         |> put_flash(:info, "Removed #{character.name} (demo)")}
      end
    else
      _ -> {:noreply, put_flash(socket, :error, "Character not found")}
    end
  end

  def handle_event("remove-character", %{"id" => id}, socket) do
    with {char_id, ""} <- Integer.parse(to_string(id)),
         %{} = character <- Enum.find(socket.assigns.characters, &(&1.id == char_id)),
         {:ok, _} <- Accounts.delete_character(character) do
      Tracking.stop_poller(character)

      remaining = Enum.reject(socket.assigns.characters, &(&1.id == character.id))
      socket = assign(socket, :characters, remaining)

      if socket.assigns.character && socket.assigns.character.id == character.id do
        case remaining do
          [next | _] ->
            socket = switch_character(socket, next)

            {:noreply,
             socket
             |> put_flash(:info, "Removed #{character.name}")
             |> push_event("character-switched", %{
               eve_id: next.eve_id,
               mask_id: socket.assigns.mask.id
             })}

          [] ->
            {:noreply, push_navigate(socket, to: ~p"/dashboard")}
        end
      else
        {:noreply,
         socket
         |> after_masks_removed()
         |> put_flash(:info, "Removed #{character.name}")}
      end
    else
      _ -> {:noreply, put_flash(socket, :error, "Character not found")}
    end
  end

  def handle_event("toggle-character-tracked", %{"id" => id}, socket) do
    with {char_id, ""} <- Integer.parse(to_string(id)),
         %{} = character <- Enum.find(socket.assigns.characters, &(&1.id == char_id)),
         {{:ok, updated}, data} <-
           Data.update_character(data(socket), character.id, fn _ ->
             %{tracked: !tracked?(character)}
           end) do
      socket =
        socket
        |> put_data(data)
        |> assign(:characters, replace_character(socket.assigns.characters, updated))
        |> then(fn socket ->
          if socket.assigns.character && socket.assigns.character.id == updated.id,
            do: assign(socket, :character, updated),
            else: socket
        end)
        |> sync_character_tracking(updated)
        |> refresh_occupants()
        |> refresh_demo_presence()

      {:noreply, socket}
    else
      _ -> {:noreply, put_flash(socket, :error, "Character not found")}
    end
  end

  def handle_event("toggle-character-visibility", %{"id" => id}, socket) do
    toggle_visibility(socket, id, fn
      %{character_on_chain: false} -> %{character_on_chain: true}
      _ -> %{character_on_chain: false, ship_on_chain: false}
    end)
  end

  def handle_event("toggle-ship-visibility", %{"id" => id}, socket) do
    toggle_visibility(socket, id, fn %{ship_on_chain: ship_on_chain} ->
      %{ship_on_chain: not ship_on_chain}
    end)
  end

  def handle_event("select-system", %{"id" => id}, socket) do
    case Integer.parse(to_string(id)) do
      {system_id, ""} ->
        if Enum.any?(socket.assigns[:systems] || [], &(&1.id == system_id)) do
          {:noreply, select_system_and_patch(socket, system_id)}
        else
          {:noreply, socket}
        end

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("select-gate-system", %{"solar" => solar}, socket) do
    case Integer.parse(to_string(solar)) do
      {solar_system_id, ""} -> {:noreply, select_gate_system(socket, solar_system_id)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("chart-range", %{"range" => range}, socket) when range in @chart_ranges do
    socket =
      socket
      |> put_setting(:chart_range, range)
      |> schedule_chart_reload()

    {:noreply, socket}
  end

  def handle_event("chart-range", _params, socket), do: {:noreply, socket}

  def handle_event("chart-view", %{"view" => view}, socket) when view in @chart_views do
    socket =
      socket
      |> put_setting(:chart_view, view)
      |> reset_chart_data(view)
      |> reload_chart_view(view)

    {:noreply, socket}
  end

  def handle_event("chart-view", _params, socket), do: {:noreply, socket}

  def handle_event("chart-toggle-series", %{"series" => series}, socket)
      when series in ~w(jumps ship_kills pod_kills npc_kills) do
    hidden = socket.assigns[:chart_hidden] || MapSet.new()

    hidden =
      if MapSet.member?(hidden, series),
        do: MapSet.delete(hidden, series),
        else: MapSet.put(hidden, series)

    {:noreply,
     socket
     |> put_setting(:chart_hidden, hidden)
     |> push_event(
       "system-chart-data",
       chart_payload(
         socket.assigns.chart_data,
         hidden,
         chart_series(socket.assigns[:chart_system])
       )
     )}
  end

  def handle_event("chart-toggle-series", _params, socket), do: {:noreply, socket}

  def handle_event("toggle-favorite", _params, socket) do
    {:noreply, toggle_favorite(socket)}
  end

  def handle_event("reset-map-settings", _params, socket) do
    socket = socket |> put_settings(Settings.map_defaults()) |> apply_tree_layout("top")
    zoom = map_zoom(socket)
    {x, y} = Mapping.home_center(pan_systems(socket), socket.assigns.map, zoom)
    {:noreply, push_event(socket, "reset-pan", %{x: x, y: y, zoom: zoom, force: true})}
  end

  def handle_event("map-layout", %{"layout" => "default"}, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      socket =
        socket
        |> put_setting(:map_scale, 100)
        |> put_setting(:map_layout, "top")
        |> apply_tree_layout("top")

      zoom = map_zoom(socket)
      {x, y} = Mapping.home_center(pan_systems(socket), socket.assigns.map, zoom)
      {:noreply, push_event(socket, "reset-pan", %{x: x, y: y, zoom: zoom})}
    end
  end

  def handle_event("map-layout", %{"layout" => layout}, socket)
      when layout in ~w(top bottom left right) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      {:noreply, socket |> put_setting(:map_layout, layout) |> apply_tree_layout(layout)}
    end
  end

  def handle_event("map-layout", _params, socket), do: {:noreply, socket}

  def handle_event("toggle-" <> _ = event, _params, socket)
      when is_map_key(@map_toggles, event) do
    key = Map.fetch!(@map_toggles, event)
    {:noreply, put_setting(socket, key, !socket.assigns[key])}
  end

  def handle_event("map-scale", %{"scale" => scale}, socket) do
    scale = parse_int(scale, 100, 50, 200)

    {:noreply,
     socket
     |> put_setting(:map_scale, scale)
     |> push_event("map-zoom", %{zoom: scale / 100})}
  end

  def handle_event("map-scale", _params, socket), do: {:noreply, socket}

  def handle_event("line-weight", %{"weight" => weight}, socket) do
    {:noreply, put_setting(socket, :line_weight, parse_int(weight, 2, 1, 5))}
  end

  def handle_event("line-weight", _params, socket), do: {:noreply, socket}

  def handle_event("node-spacing", %{"spacing" => spacing}, socket) do
    socket = put_setting(socket, :node_spacing, parse_int(spacing, 100, 50, 200))
    socket = socket |> apply_tree_layout(socket.assigns.map_layout || "top")
    zoom = map_zoom(socket)
    {x, y} = Mapping.home_center(pan_systems(socket), socket.assigns.map, zoom)
    {:noreply, push_event(socket, "reset-pan", %{x: x, y: y, zoom: zoom})}
  end

  def handle_event("node-spacing", _params, socket), do: {:noreply, socket}

  def handle_event("node-roundness", %{"roundness" => roundness}, socket)
      when roundness in ~w(square rounded oval) do
    {:noreply, put_setting(socket, :node_roundness, roundness)}
  end

  def handle_event("node-roundness", _params, socket), do: {:noreply, socket}

  def handle_event("background-image", %{"background" => background}, socket) do
    background = background |> to_string() |> String.trim()

    attrs =
      if background == "" do
        %{background_image: nil}
      else
        %{background_image: background, show_background_video: false}
      end

    {:noreply, put_settings(socket, attrs)}
  end

  def handle_event("background-image", _params, socket), do: {:noreply, socket}

  def handle_event("toggle-background-image", _params, socket) do
    {:noreply, put_setting(socket, :show_background_image, !socket.assigns.show_background_image)}
  end

  def handle_event("toggle-background-video", _params, socket) do
    if socket.assigns.background_image in [nil, ""] do
      {:noreply,
       put_setting(socket, :show_background_video, !socket.assigns.show_background_video)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("toggle-new-mask", _params, socket) do
    {:noreply, update(socket, :new_mask_open, &(!&1))}
  end

  def handle_event("cancel-new-mask", _params, socket) do
    {:noreply, socket |> assign(:new_mask_open, false) |> assign(:mask_errors, [])}
  end

  def handle_event("create-mask", params, socket) do
    if admin?(socket) do
      attrs =
        %{
          name: params |> Map.get("name", "") |> to_string() |> String.trim(),
          owner_character_id: socket.assigns.character.id
        }
        |> with_corporation(parse_corporation_id(params["corporation_id"]))

      case Data.create_mask(data(socket), attrs, socket.assigns.character) do
        {{:ok, mask}, data} ->
          {:noreply,
           socket
           |> put_data(data)
           |> assign_masks()
           |> assign(:new_mask_open, false)
           |> assign(:mask_errors, [])
           |> put_flash(:info, "Created #{mask.name}")}

        {{:error, changeset}, data} ->
          {:noreply,
           socket
           |> put_data(data)
           |> assign(:new_mask_open, true)
           |> assign(:mask_errors, changeset_errors(changeset))
           |> flash_changeset_errors(changeset)}
      end
    else
      {:noreply, put_flash(socket, :error, "Admin access required")}
    end
  end

  def handle_event("add-mask-corporation", params, socket) do
    with true <- admin?(socket),
         {:ok, mask} <- scoped_admin_mask(socket, params["mask_id"]),
         {corporation_id, ""} <- Integer.parse(to_string(params["corporation_id"] || "")),
         name when name != "" <- String.trim(to_string(params["name"] || "")) do
      case Data.add_mask_corporation(data(socket), mask, corporation_id, name) do
        {{:ok, _mask}, data} ->
          {:noreply,
           socket
           |> put_data(data)
           |> assign_masks()
           |> ensure_active_mask_visible()
           |> put_flash(:info, "Added #{name} to #{mask.name}")}

        {{:error, :not_found}, _data} ->
          {:noreply, put_flash(socket, :error, "Mask not found")}

        {{:error, changeset}, data} ->
          {:noreply, socket |> put_data(data) |> flash_changeset_errors(changeset)}
      end
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      {:error, :personal} ->
        {:noreply, put_flash(socket, :error, "The personal mask cannot be administered")}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "Mask not found")}

      _ ->
        {:noreply, put_flash(socket, :error, "Corporation is invalid")}
    end
  end

  def handle_event("remove-mask-corporation", params, socket) do
    with true <- admin?(socket),
         {:ok, mask} <- scoped_admin_mask(socket, params["mask_id"] || params["mask-id"]),
         {corporation_id, ""} <-
           Integer.parse(to_string(params["corporation_id"] || params["corporation-id"] || "")) do
      case Data.remove_mask_corporation(data(socket), mask, corporation_id) do
        {{:ok, _mask}, data} ->
          {:noreply,
           socket
           |> put_data(data)
           |> assign_masks()
           |> ensure_active_mask_visible()
           |> put_flash(:info, "Removed corporation from #{mask.name}")}

        {{:error, :not_found}, _data} ->
          {:noreply, put_flash(socket, :error, "Mask not found")}

        {{:error, changeset}, data} ->
          {:noreply, socket |> put_data(data) |> flash_changeset_errors(changeset)}
      end
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      {:error, :personal} ->
        {:noreply, put_flash(socket, :error, "The personal mask cannot be administered")}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "Mask not found")}

      _ ->
        {:noreply, put_flash(socket, :error, "Corporation not found")}
    end
  end

  def handle_event("set-branding", params, %{assigns: %{demo?: true}} = socket) do
    case params["corporation_id"] do
      value when value in [nil, ""] ->
        state = Demo.set_branding(data(socket), nil)

        {:noreply,
         socket
         |> put_data(state)
         |> assign(:branding, nil)
         |> assign(:page_title, "zTripwire")
         |> push_favicon()
         |> put_flash(:info, "Branding reset to zTripwire (demo)")}

      value ->
        with {id, ""} <- Integer.parse(to_string(value)),
             %{} = corporation <- Enum.find(Demo.corporations(data(socket)), &(&1.id == id)) do
          state = Demo.set_branding(data(socket), corporation)
          branding = Demo.branding(state)

          {:noreply,
           socket
           |> put_data(state)
           |> assign(:branding, branding)
           |> assign(:page_title, branding.name)
           |> push_favicon()
           |> put_flash(:info, "Branding set to #{corporation.name} (demo)")}
        else
          _ -> {:noreply, put_flash(socket, :error, "Corporation is invalid")}
        end
    end
  end

  def handle_event("set-branding", params, socket) do
    with true <- admin?(socket) do
      case branding_selection(params["corporation_id"]) do
        :default ->
          case Accounts.set_branding(nil) do
            {:ok, _branding} ->
              {:noreply,
               socket
               |> assign_branding()
               |> put_flash(:info, "Branding reset to zTripwire")}

            _ ->
              {:noreply, put_flash(socket, :error, "Could not update branding")}
          end

        {:ok, corporation} ->
          branding = %{corporation_id: corporation.id, name: corporation.name}

          case Accounts.set_branding(branding) do
            {:ok, _branding} ->
              {:noreply,
               socket
               |> assign_branding()
               |> put_flash(:info, "Branding set to #{corporation.name}")}

            _ ->
              {:noreply, put_flash(socket, :error, "Could not update branding")}
          end

        :invalid ->
          {:noreply, put_flash(socket, :error, "Corporation is invalid")}
      end
    else
      false -> {:noreply, put_flash(socket, :error, "Admin access required")}
    end
  end

  def handle_event("add-mask-member", params, %{assigns: %{demo?: true}} = socket) do
    with true <- admin?(socket),
         %{} = mask <- Demo.get_mask(data(socket), params["mask_id"]),
         {eve_id, ""} <- Integer.parse(to_string(params["eve_id"] || "")),
         name when name != "" <- String.trim(to_string(params["name"] || "")) do
      case Demo.add_member(data(socket), mask.id, eve_id, name) do
        {{:ok, member}, state} ->
          {:noreply,
           socket
           |> put_data(state)
           |> put_flash(:info, "Added #{member.name} to #{mask.name}")}

        {{:error, _}, _state} ->
          {:noreply, put_flash(socket, :error, "Member is invalid")}
      end
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      _ ->
        {:noreply, put_flash(socket, :error, "Member is invalid")}
    end
  end

  def handle_event("add-mask-member", params, socket) do
    with true <- admin?(socket),
         {:ok, mask} <- scoped_admin_mask(socket, params["mask_id"]),
         {:ok, member} <- scoped_upsert_member(params),
         true <- scoped_member?(socket, mask, member),
         {:ok, _} <- Masks.add_membership(mask, member) do
      {:noreply,
       socket
       |> assign_masks()
       |> put_flash(:info, "Added #{member.name} to #{mask.name}")}
    else
      false ->
        {:noreply,
         put_flash(socket, :error, "Member is outside this mask's corporation or alliance")}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, "Demo admins are scoped to demo masks")}

      {:error, :personal} ->
        {:noreply, put_flash(socket, :error, "The personal mask cannot be administered")}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "Mask not found")}

      {:error, changeset} ->
        {:noreply, flash_changeset_errors(socket, changeset)}
    end
  end

  def handle_event("remove-mask-member", params, %{assigns: %{demo?: true}} = socket) do
    mask = Demo.get_mask(data(socket), params["mask_id"] || params["mask-id"])

    member_id =
      case Integer.parse(to_string(params["character_id"] || params["character-id"] || "0")) do
        {id, ""} -> id
        _ -> 0
      end

    with true <- admin?(socket),
         %{} = mask <- mask,
         {{:ok, member}, state} <- Demo.remove_member(data(socket), mask.id, member_id) do
      {:noreply,
       socket
       |> put_data(state)
       |> assign_masks()
       |> ensure_active_mask_visible()
       |> put_flash(:info, "Removed #{member.name} from #{mask.name}")}
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      _ ->
        {:noreply, put_flash(socket, :error, "Member not found")}
    end
  end

  def handle_event("remove-mask-member", params, socket) do
    with true <- admin?(socket),
         {:ok, mask} <- scoped_admin_mask(socket, params["mask_id"] || params["mask-id"]),
         member when not is_nil(member) <-
           Accounts.get_character(params["character_id"] || params["character-id"]),
         true <- scoped_member?(socket, mask, member),
         {:ok, _} <- Masks.remove_membership(mask, member) do
      {:noreply,
       socket
       |> assign_masks()
       |> put_flash(:info, "Removed #{member.name} from #{mask.name}")}
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      nil ->
        {:noreply, put_flash(socket, :error, "Member not found")}

      {:error, :forbidden} ->
        {:noreply, put_flash(socket, :error, "Demo admins are scoped to demo masks")}

      {:error, :personal} ->
        {:noreply, put_flash(socket, :error, "The personal mask cannot be administered")}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "Mask not found")}
    end
  end

  def handle_event("delete-mask", %{"id" => id}, socket) do
    with true <- admin?(socket),
         {:ok, mask} <- scoped_admin_mask(socket, id) do
      case Data.delete_mask_full(data(socket), mask) do
        {{:ok, _mask}, data} ->
          {:noreply,
           socket
           |> put_data(data)
           |> after_masks_removed()
           |> put_flash(:info, "Deleted #{mask.name}")}

        {{:error, _reason}, data} ->
          {:noreply, socket |> put_data(data) |> put_flash(:error, "Could not delete the mask")}
      end
    else
      false ->
        {:noreply, put_flash(socket, :error, "Admin access required")}

      {:error, :personal} ->
        {:noreply, put_flash(socket, :error, "The personal mask cannot be deleted")}

      {:error, :not_found} ->
        {:noreply, put_flash(socket, :error, "Mask not found")}
    end
  end

  def handle_event("global-paste", params, socket) do
    text = Map.get(params, "text", "") |> to_string()
    socket = clear_flash(socket)

    if byte_size(text) > @max_paste_bytes do
      {:noreply, put_flash(socket, :error, "Scan paste is too large")}
    else
      paste_signatures(socket, text)
    end
  end

  def handle_event("delete-stale", _params, socket) do
    case {socket.assigns.stale_system_id, socket.assigns.stale_ids} do
      {nil, _} ->
        {:noreply, socket}

      {_, []} ->
        {:noreply, socket}

      {system_id, stale_ids} ->
        stale_set = MapSet.new(stale_ids)

        case Data.get_system(data(socket), system_id) do
          nil ->
            {:noreply, socket}

          system ->
            deleted =
              system_id
              |> then(&Data.list_signatures(data(socket), &1))
              |> Enum.filter(&(&1.site_type != "gate" and MapSet.member?(stale_set, &1.sig_id)))

            {socket, deleted} =
              Enum.reduce(deleted, {socket, []}, fn signature, {socket, acc} ->
                {{:ok, removed}, data} =
                  Data.delete_signature(data(socket), signature, socket.assigns.character)

                {put_data(socket, data), acc ++ [removed]}
              end)

            {{dropped, linked, hidden}, data} =
              Data.sync_map_after_signature_change(data(socket), system, deleted)

            socket = put_data(socket, data)

            {:noreply,
             socket
             |> push_signature_history(
               system.id,
               {:batch, Enum.map(deleted, &{:delete, signature_history_attrs(&1)})}
             )
             |> assign(:stale_ids, [])
             |> assign(:stale_system_id, nil)
             |> reload_map_from_sync(dropped, linked, hidden)
             |> reload_signatures()
             |> put_flash(:info, stale_flash(deleted, dropped, linked, hidden))}
        end
    end
  end

  def handle_event("dismiss-stale", _params, socket) do
    {:noreply, socket |> assign(:stale_ids, []) |> assign(:stale_system_id, nil)}
  end

  def handle_event("open-add", _params, socket) do
    socket = clear_sig_modal_target(socket)

    case signature_target(socket) do
      {:ok, system, _promote?} ->
        {:noreply, socket |> select_signature_system(system) |> open_signature_add()}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("open-edit", %{"id" => id}, socket) do
    case selected_signature(socket, id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Signature not found")}

      sig ->
        {:noreply, open_signature_edit(socket, sig)}
    end
  end

  def handle_event("close-sig-modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:sig_modal_open, false)
     |> assign(:sig_edit_id, nil)
     |> assign(:sig_errors, [])
     |> clear_sig_modal_target()}
  end

  def handle_event("delete-signature", %{"id" => id}, socket) do
    case selected_signature(socket, id) do
      nil ->
        {:noreply, socket}

      signature ->
        case delete_signature_data(socket, signature) do
          {:ok, socket} ->
            {:noreply,
             socket
             |> push_signature_history(
               signature.map_system_id,
               {:delete, signature_history_attrs(signature)}
             )
             |> assign(:sig_modal_open, false)
             |> assign(:sig_edit_id, nil)
             |> assign(:sig_errors, [])
             |> clear_sig_modal_target()}

          {:error, socket} ->
            {:noreply, socket}
        end
    end
  end

  def handle_event("undo", _params, socket) do
    case socket.assigns.selected_system_id do
      nil -> {:noreply, put_flash(socket, :error, "Select a system before undoing")}
      system_id -> {:noreply, apply_signature_history_step(socket, system_id, :undo)}
    end
  end

  def handle_event("redo", _params, socket) do
    case socket.assigns.selected_system_id do
      nil -> {:noreply, put_flash(socket, :error, "Select a system before redoing")}
      system_id -> {:noreply, apply_signature_history_step(socket, system_id, :redo)}
    end
  end

  def handle_event("sig-form-change", %{"sig" => params}, socket) do
    previous = socket.assigns.sig_form
    form = Map.merge(previous, params)
    form = form |> autofill_wormhole(previous, params) |> refresh_quick_types(socket)

    {:noreply, assign(socket, :sig_form, form)}
  end

  def handle_event("sig-type-pick", %{"code" => code}, socket) do
    previous = socket.assigns.sig_form
    form = Map.put(previous, "wormhole_code", String.upcase(code))

    form =
      form
      |> autofill_wormhole(previous, %{"wormhole_code" => code})
      |> refresh_quick_types(socket)

    {:noreply, assign(socket, :sig_form, form)}
  end

  def handle_event("sig-other-type-pick", %{"code" => code}, socket) do
    previous = socket.assigns.sig_form
    form = Map.put(previous, "other_wormhole_code", String.upcase(code))

    form =
      form
      |> autofill_wormhole(previous, %{"other_wormhole_code" => code})
      |> refresh_quick_types(socket)

    {:noreply, assign(socket, :sig_form, form)}
  end

  def handle_event("sig-leads-pick", %{"value" => value}, socket) do
    form = socket.assigns.sig_form |> Map.put("leads_to", value) |> refresh_quick_types(socket)

    {:noreply, assign(socket, :sig_form, form)}
  end

  def handle_event("sig-clear-leads", _params, socket) do
    form = socket.assigns.sig_form |> Map.put("leads_to", "") |> refresh_quick_types(socket)

    {:noreply, assign(socket, :sig_form, form)}
  end

  def handle_event("save-signature", %{"sig" => params}, socket) do
    promoted? =
      is_nil(socket.assigns.selected_system_id) and is_nil(socket.assigns[:sig_modal_target_id])

    case ensure_signature_system(socket) do
      {:ok, system, socket} ->
        existing =
          socket.assigns.sig_edit_id &&
            Data.get_signature(data(socket), socket.assigns.sig_edit_id)

        attrs =
          params
          |> signature_attrs(existing)
          |> ensure_signature_id(socket, system, existing)

        case socket.assigns.sig_edit_id do
          nil ->
            case Data.create_signature(data(socket), system, attrs, socket.assigns.character) do
              {{:ok, sig}, data} ->
                {:noreply,
                 socket
                 |> put_data(data)
                 |> push_signature_history(system.id, {:add, signature_history_attrs(sig)})
                 |> assign(:sig_modal_open, false)
                 |> assign(:sig_edit_id, nil)
                 |> assign(:sig_errors, [])
                 |> clear_sig_modal_target()
                 |> sync_map_hole_type(system, nil, sig_hole_code(attrs))
                 |> apply_sig_links(sig, params)
                 |> apply_gate_link(sig)
                 |> sync_signature_map(system, sig)
                 |> reload_signatures()
                 |> reload_map()
                 |> put_flash(:info, added_flash(system, promoted?))}

              {{:error, changeset}, data} ->
                {:noreply,
                 socket |> put_data(data) |> assign(:sig_errors, changeset_errors(changeset))}
            end

          id ->
            sig = Data.get_signature!(data(socket), id)
            old_attrs = signature_history_attrs(sig)

            case Data.update_signature(data(socket), sig, attrs, socket.assigns.character) do
              {{:ok, sig}, data} ->
                {:noreply,
                 socket
                 |> put_data(data)
                 |> push_signature_history(
                   system.id,
                   {:update, old_attrs, signature_history_attrs(sig)}
                 )
                 |> assign(:sig_modal_open, false)
                 |> assign(:sig_edit_id, nil)
                 |> assign(:sig_errors, [])
                 |> clear_sig_modal_target()
                 |> sync_map_hole_type(system, sig_hole_code(sig), sig_hole_code(attrs))
                 |> apply_sig_links(sig, params)
                 |> apply_gate_link(sig)
                 |> sync_signature_map(system, sig)
                 |> reload_signatures()
                 |> reload_map()
                 |> put_flash(:info, "Signature updated")}

              {{:error, changeset}, data} ->
                {:noreply,
                 socket |> put_data(data) |> assign(:sig_errors, changeset_errors(changeset))}
            end
        end

      {:error, message, socket} ->
        {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("switch-character", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.characters, &(to_string(&1.id) == to_string(id))) do
      nil ->
        {:noreply, put_flash(socket, :error, "Character not found")}

      character ->
        if socket.assigns.character && socket.assigns.character.id == character.id do
          {:noreply, socket}
        else
          socket = switch_character(socket, character)

          {:noreply,
           push_event(socket, "character-switched", %{
             eve_id: character.eve_id,
             mask_id: socket.assigns.mask.id
           })}
        end
    end
  end

  def handle_event("switch-mask", %{"id" => id}, socket) do
    case Integer.parse(to_string(id)) do
      {mask_id, ""} -> switch_to_mask(socket, mask_id)
      _ -> {:noreply, put_flash(socket, :error, "Mask not found")}
    end
  end

  def handle_event("new-map", _params, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      mask = socket.assigns.mask
      count = length(Data.list_maps_for_mask(data(socket), mask.id))
      name = "Chain #{count + 1}"
      current = socket.assigns.map

      attrs =
        %{name: name, mask_id: mask.id}
        |> then(fn attrs ->
          if current do
            Map.merge(attrs, %{
              home_solar_system_id: current.home_solar_system_id,
              home_name: current.home_name
            })
          else
            attrs
          end
        end)

      case Data.create_map(data(socket), attrs) do
        {{:ok, map}, data} ->
          socket = put_data(socket, data)

          {:noreply,
           socket
           |> assign(:maps, Data.list_maps_for_mask(data(socket), mask.id))
           |> assign_active_map(map)
           |> apply_tree_layout(socket.assigns.map_layout || "top")
           |> put_flash(:info, "Created #{name}")}

        {{:error, changeset}, data} ->
          {:noreply, socket |> put_data(data) |> flash_changeset_errors(changeset)}
      end
    end
  end

  def handle_event("switch-map", %{"id" => id}, socket) do
    cond do
      socket.assigns[:map_locked] ->
        {:noreply, put_flash(socket, :error, "Map is locked")}

      true ->
        switch_to_map(socket, parse_id(id))
    end
  end

  def handle_event("delete-map", %{"id" => id}, socket) do
    if socket.assigns[:map_locked] do
      {:noreply, put_flash(socket, :error, "Map is locked")}
    else
      mask = socket.assigns.mask
      maps = Data.list_maps_for_mask(data(socket), mask.id)
      target = Enum.find(maps, &(to_string(&1.id) == to_string(id)))

      if target do
        current? = socket.assigns.map && socket.assigns.map.id == target.id
        primary? = List.first(maps) == target

        case Data.delete_map_full(data(socket), target) do
          {{:ok, _deleted}, data} ->
            socket =
              put_data(socket, data)
              |> assign(:map_modal_open, false)
              |> drop_collapsed_map(target.id)

            socket =
              if current? do
                {replacement, socket} = replacement_map(socket, mask)
                assign_active_map(socket, replacement)
              else
                socket
              end

            socket =
              socket
              |> assign(:maps, Data.list_maps_for_mask(data(socket), mask.id))
              |> after_map_replaced()
              |> restart_pollers_for(primary?)

            {:noreply, put_flash(socket, :info, "Deleted #{target.name}")}

          {{:error, _reason}, data} ->
            {:noreply,
             socket
             |> put_data(data)
             |> put_flash(:error, "Could not delete #{target.name}")}
        end
      else
        {:noreply, put_flash(socket, :error, "Map not found")}
      end
    end
  end

  def handle_event("refresh-occupants", _params, socket) do
    {:noreply, refresh_occupants(socket)}
  end

  defp admin?(%{assigns: %{character: character}}), do: Accounts.admin?(character)
  defp admin?(%{character: character}), do: Accounts.admin?(character)
  defp admin?(_), do: false

  defp authorize_tab(socket, "admin") do
    if admin?(socket) do
      {:ok, socket}
    else
      {:error, put_flash(socket, :error, "Admin access required")}
    end
  end

  defp authorize_tab(socket, _tab), do: {:ok, socket}

  defp assign_branding(socket) do
    branding = Accounts.branding()

    socket
    |> assign(:branding, branding)
    |> assign(:page_title, if(branding, do: branding.name, else: "zTripwire"))
    |> push_favicon()
  end

  defp push_favicon(socket) do
    push_event(socket, "set-favicon", %{
      href: ZtripwireWeb.Layouts.favicon_href(socket.assigns.branding)
    })
  end

  defp branding_selection(""), do: :default

  defp branding_selection(value) when is_binary(value) do
    with {id, ""} <- Integer.parse(value),
         %{id: ^id} = corporation <- Enum.find(Accounts.list_corporations(), &(&1.id == id)) do
      {:ok, corporation}
    else
      _ -> :invalid
    end
  end

  defp branding_selection(_), do: :invalid

  defp session_characters(session, current) do
    session_chars =
      session |> ZtripwireWeb.SessionUser.ids() |> Accounts.list_characters_by_eve_ids()

    account_chars =
      case current do
        %{} = character -> Accounts.list_account_characters(character)
        _ -> []
      end

    (session_chars ++ account_chars)
    |> Enum.uniq_by(& &1.id)
  end

  defp replace_character(characters, character) do
    Enum.map(characters, fn
      %{id: id} = other -> if id == character.id, do: character, else: other
    end)
  end

  defp demo?(%{assigns: %{demo?: true}}), do: true
  defp demo?(_), do: false

  defp assign_claim_admin(socket, %{} = character) do
    claim? = not Accounts.admin?(character) and not Accounts.admin_exists?()

    socket
    |> assign(:claim_admin?, claim?)
    |> assign(:claim_admin_modal?, claim?)
  end

  defp masks_for_admin(%{assigns: %{demo?: true, demo_state: state}}) do
    Demo.list_admin_masks(state)
  end

  defp masks_for_admin(socket), do: admin_masks_for(socket.assigns.character)

  defp admin_masks_for(character) do
    Masks.list_admin_masks(character.id)
  end

  defp mask_options(%{assigns: %{demo?: true, demo_state: state}}) do
    Demo.list_masks_for_characters(state)
  end

  defp mask_options(socket), do: Masks.list_masks_for_characters(socket.assigns.characters)

  defp assign_masks(socket) do
    socket
    |> assign(:masks, mask_options(socket))
    |> assign(:admin_masks, masks_for_admin(socket))
    |> assign_mask_corporations()
    |> assign(:corporations, corporation_options(socket))
  end

  defp assign_mask_corporations(
         %{assigns: %{demo?: true, demo_state: state, admin_masks: admin_masks}} = socket
       ) do
    mask_ids = Enum.map(admin_masks, & &1.id)
    assign(socket, :mask_corporations, Demo.mask_corporations_for_masks(state, mask_ids))
  end

  defp assign_mask_corporations(socket) do
    mask_ids = Enum.map(socket.assigns.admin_masks, & &1.id)
    assign(socket, :mask_corporations, Masks.mask_corporations_for_masks(mask_ids))
  end

  defp corporation_options(%{assigns: %{demo?: true, demo_state: state}}),
    do: Demo.corporations(state)

  defp corporation_options(_socket), do: Accounts.list_corporations()

  defp ensure_active_mask_visible(socket) do
    if Enum.any?(socket.assigns.masks, &(&1.id == socket.assigns.mask.id)) do
      socket
    else
      case List.first(socket.assigns.masks) do
        nil ->
          socket

        next ->
          {map, socket} = replacement_map(socket, next)

          socket
          |> assign(:mask, next)
          |> assign(:maps, Data.list_maps_for_mask(data(socket), next.id))
          |> assign_active_map(map)
      end
    end
  end

  defp after_masks_removed(socket) do
    socket = assign_masks(socket)

    if Enum.any?(socket.assigns.masks, &(&1.id == socket.assigns.mask.id)) do
      socket
    else
      case List.first(socket.assigns.masks) do
        nil ->
          socket

        next ->
          {map, socket} = replacement_map(socket, next)

          socket
          |> assign(:mask, next)
          |> assign(:maps, Data.list_maps_for_mask(data(socket), next.id))
          |> assign_active_map(map)
      end
    end
  end

  defp scoped_admin_mask(socket, id) do
    with {mask_id, ""} <- Integer.parse(to_string(id || "")),
         %{} = mask <- Enum.find(socket.assigns[:admin_masks] || [], &(&1.id == mask_id)) do
      cond do
        mask.kind == "personal" -> {:error, :personal}
        true -> {:ok, mask}
      end
    else
      _ -> {:error, :not_found}
    end
  end

  defp scoped_member?(socket, %{kind: "corporation"} = mask, member),
    do: member.corporation_id in [nil | Data.mask_corporation_ids(data(socket), mask)]

  defp scoped_member?(_socket, %{kind: "alliance", eve_owner_id: owner}, member)
       when is_integer(owner),
       do: member.alliance_id in [nil, owner]

  defp scoped_member?(_socket, %{kind: "demo"}, member), do: not is_nil(member)
  defp scoped_member?(_socket, %{kind: "personal"}, _member), do: false
  defp scoped_member?(_socket, _mask, member), do: not is_nil(member)

  defp with_corporation(attrs, nil), do: Map.put(attrs, :kind, "custom")

  defp with_corporation(attrs, corporation_id) do
    Map.merge(attrs, %{
      kind: "corporation",
      eve_owner_id: corporation_id,
      owner_type: "corporation"
    })
  end

  defp parse_corporation_id(value) do
    case Integer.parse(to_string(value || "")) do
      {id, ""} -> id
      _ -> nil
    end
  end

  defp scoped_upsert_member(%{"eve_id" => eve_id, "name" => name}) do
    with {id, ""} <- Integer.parse(to_string(eve_id || "")),
         trimmed when trimmed != "" <- String.trim(to_string(name || "")) do
      Accounts.upsert_character(%{eve_id: id, name: trimmed})
    else
      _ -> {:error, %Ecto.Changeset{errors: [member: {"is invalid", []}], data: %{}, params: %{}}}
    end
  end

  defp scoped_upsert_member(_), do: {:error, :forbidden}

  defp apply_tree_layout(%{assigns: %{map: map}} = socket, layout) when not is_nil(map) do
    apply_tree_layout_with_home(socket, layout, map)
  end

  defp apply_tree_layout(socket, _layout), do: socket

  defp apply_tree_layout_with_home(%{assigns: assigns} = socket, layout, map) do
    spacing = spacing_factor(assigns[:node_spacing])
    chain = chain_systems(socket, map)
    chain_connections = Data.list_connections_with_endpoints(data(socket), map.mask_id)
    thera = thera_overlay(socket, chain)
    character_systems = known_space_systems(socket, chain ++ thera.systems)
    systems = chain ++ thera.systems ++ character_systems
    connections = chain_connections ++ thera.connections
    layout_connections = layout_connections(systems, connections)
    {leaves, favorite_reason, favorite_cache} = favorite_leaves(socket, chain)
    root_id = home_root_id(chain, map)

    positions =
      layout_positions(
        systems ++ Enum.map(leaves, & &1.system),
        layout_connections ++ leaf_connections(leaves),
        layout,
        spacing,
        root_id
      )

    chain_positions = Map.take(positions, Enum.map(chain, & &1.id))

    {{:ok, _}, data} = Data.put_view_positions(data(socket), map, chain_positions)
    socket = put_data(socket, data)

    systems = Enum.map(systems, &place(&1, positions))

    socket
    |> assign(:systems, systems)
    |> assign(:connections, connections)
    |> assign(:character_system_ids, MapSet.new(character_systems, & &1.id))
    |> assign(:favorite_leaves, position_leaves(leaves, positions, systems))
    |> assign(:favorite_reason, favorite_reason)
    |> assign(:favorite_cache, favorite_cache)
  end

  defp thera_overlay(%{assigns: %{include_thera: true} = assigns}, chain) do
    Ztripwire.EVEScout.overlay(assigns[:thera_entries] || [], chain)
  end

  defp thera_overlay(_socket, _chain), do: %{systems: [], connections: []}

  defp known_space_systems(%{assigns: %{show_all: true} = assigns}, existing) do
    seen = MapSet.new(existing, & &1.solar_system_id)

    assigns[:characters]
    |> List.wrap()
    |> Enum.reduce({seen, []}, fn character, {seen, systems} ->
      with true <- Map.get(character, :tracked, true) != false,
           true <- Map.get(character, :character_on_chain, true) != false,
           solar when is_integer(solar) <- character_solar(assigns, character),
           false <- MapSet.member?(seen, solar) do
        system = character_system(assigns, character, solar)
        {MapSet.put(seen, solar), systems ++ [system]}
      else
        _ -> {seen, systems}
      end
    end)
    |> elem(1)
  end

  defp known_space_systems(_socket, _existing), do: []

  defp character_solar(assigns, character) do
    location = Map.get(assigns[:known_space_locations] || %{}, character.eve_id, %{})
    solar = location[:solar_system_id] || location["solar_system_id"]

    cond do
      is_integer(solar) ->
        solar

      true ->
        case Tracking.presence(character.eve_id) do
          %{} = presence when map_size(presence) > 0 ->
            presence[:solar_system_id]

          _ ->
            presence = Map.get(assigns[:presences] || %{}, character.eve_id, %{})
            presence[:solar_system_id]
        end
    end
  end

  defp character_system(assigns, character, solar) do
    location = Map.get(assigns[:known_space_locations] || %{}, character.eve_id, %{})
    presence = Tracking.presence(character.eve_id) || %{}

    name =
      location[:system_name] || presence[:system_name] || Systems.name_for(solar) ||
        "System #{solar}"

    attrs =
      solar
      |> Systems.sde_attrs(name)
      |> Map.merge(%{
        id: -solar,
        solar_system_id: solar,
        name: name,
        x: 0.0,
        y: 0.0
      })

    struct(Ztripwire.Mapping.MapSystem, attrs)
  end

  defp leaf_connections(leaves) do
    Enum.map(leaves, fn leaf ->
      {%Ztripwire.Mapping.MapConnection{
         from_system_id: leaf.parent.id,
         to_system_id: leaf.system.id,
         jumps: leaf.jumps
       }, leaf.parent, leaf.system}
    end)
  end

  defp position_leaves(leaves, positions, systems) do
    by_id = Map.new(systems, &{&1.id, &1})

    Enum.map(leaves, fn leaf ->
      %{
        leaf
        | system: place(leaf.system, positions),
          parent: Map.get(by_id, leaf.parent.id, leaf.parent)
      }
    end)
  end

  defp place(system, positions) do
    case Map.get(positions, system.id) do
      %{x: x, y: y} -> %{system | x: x, y: y}
      _ -> system
    end
  end

  defp favorite_leaves(%{assigns: %{show_favorites: true}} = socket, systems) do
    ids = favorite_system_ids(socket)
    key = favorite_cache_key(ids, systems)

    case socket.assigns[:favorite_cache] do
      {^key, leaves, reason} ->
        {leaves, reason, socket.assigns[:favorite_cache]}

      _ ->
        {leaves, reason} =
          case Ztripwire.Favorites.plan(ids, systems) do
            {:ok, leaves} -> {leaves, nil}
            {:error, reason} -> {[], reason}
          end

        {leaves, reason, {key, leaves, reason}}
    end
  end

  defp favorite_leaves(_socket, _systems), do: {[], nil, nil}

  defp favorite_cache_key(ids, systems) do
    chain = systems |> Enum.map(&{&1.id, &1.solar_system_id}) |> Enum.sort()
    {chain, ids |> MapSet.to_list() |> Enum.sort()}
  end

  defp refresh_map_favorites(%{assigns: %{map: nil}} = socket) do
    socket
    |> assign(:favorite_leaves, [])
    |> assign(:favorite_reason, nil)
    |> assign(:favorite_cache, nil)
  end

  defp refresh_map_favorites(%{assigns: %{show_favorites: true}} = socket),
    do: apply_tree_layout(socket, socket.assigns[:map_layout] || "top")

  defp refresh_map_favorites(socket) do
    socket
    |> assign(:favorite_leaves, [])
    |> assign(:favorite_reason, nil)
    |> assign(:favorite_cache, nil)
  end

  defp layout_connections(systems, connections) do
    ids = MapSet.new(systems, & &1.id)

    connections
    |> Enum.filter(fn {_conn, from, to} ->
      MapSet.member?(ids, from.id) and MapSet.member?(ids, to.id)
    end)
    |> Mapping.drawn_connections()
  end

  defp home_root_id(systems, %{home_solar_system_id: solar}) when is_integer(solar) do
    case Enum.find(systems, &(&1.solar_system_id == solar)) do
      %{id: id} -> id
      _ -> nil
    end
  end

  defp home_root_id(_, _), do: nil

  defp normalize_layout("top"), do: "down"
  defp normalize_layout("bottom"), do: "up"
  defp normalize_layout("left"), do: "right"
  defp normalize_layout("right"), do: "left"

  defp layout_positions(systems, connections, layout, spacing, nil),
    do: Mapping.tree_layout(systems, connections, normalize_layout(layout), spacing)

  defp layout_positions(systems, connections, layout, spacing, home_id),
    do:
      Mapping.tree_layout(systems, connections, normalize_layout(layout), spacing,
        root_id: home_id
      )

  defp spacing_factor(nil), do: 1.0
  defp spacing_factor(spacing) when is_number(spacing), do: spacing / 100
  defp spacing_factor(_), do: 1.0

  defp chain_systems(socket, map \\ nil) do
    map = map || socket.assigns.map

    systems =
      Data.list_chain_systems(data(socket), map, socket.assigns.show_all)

    systems
    |> drop_stale_systems(socket, map)
    |> with_favorites(socket)
  end

  defp drop_stale_systems(systems, _socket, nil), do: systems

  defp drop_stale_systems(systems, _socket, %{mask_id: nil}), do: systems

  defp drop_stale_systems([], _socket, _map), do: []

  defp drop_stale_systems(systems, socket, %{mask_id: mask_id} = map) do
    ids = MapSet.new(systems, & &1.id)
    connections = Data.list_connections_with_endpoints(data(socket), mask_id)

    chain_ids =
      data(socket)
      |> Data.list_chain_systems(map, false)
      |> Enum.reject(& &1.detached)
      |> MapSet.new(& &1.id)

    content_ids = MapSet.new(Data.list_content_system_ids(data(socket), mask_id))

    occupied =
      data(socket)
      |> Data.occupants(mask_id, socket.assigns[:mask])
      |> MapSet.new(& &1.system_id)

    linked =
      Enum.reduce(connections, MapSet.new(), fn {_connection, from, to}, acc ->
        acc |> MapSet.put(from.id) |> MapSet.put(to.id)
      end)

    seeds =
      chain_ids
      |> MapSet.union(content_ids)
      |> MapSet.union(occupied)
      |> MapSet.union(linked)
      |> MapSet.intersection(ids)

    keep = connected_system_ids(systems, connections, seeds)

    Enum.filter(systems, &MapSet.member?(keep, &1.id))
  end

  defp connected_system_ids(systems, connections, seeds) do
    ids = MapSet.new(systems, & &1.id)

    adjacency =
      Enum.reduce(connections, %{}, fn {_connection, from, to}, acc ->
        if MapSet.member?(ids, from.id) and MapSet.member?(ids, to.id) do
          acc
          |> Map.update(from.id, [to.id], &[to.id | &1])
          |> Map.update(to.id, [from.id], &[from.id | &1])
        else
          acc
        end
      end)

    MapSet.intersection(seeds, ids)
    |> MapSet.to_list()
    |> :queue.from_list()
    |> reachable_ids(adjacency, MapSet.intersection(seeds, ids))
  end

  defp reachable_ids(queue, adjacency, seen) do
    case :queue.out(queue) do
      {:empty, _queue} ->
        seen

      {{:value, id}, rest} ->
        {rest, seen} =
          adjacency
          |> Map.get(id, [])
          |> Enum.reduce({rest, seen}, fn neighbor, {queue, visited} ->
            if MapSet.member?(visited, neighbor) do
              {queue, visited}
            else
              {:queue.in(neighbor, queue), MapSet.put(visited, neighbor)}
            end
          end)

        reachable_ids(rest, adjacency, seen)
    end
  end

  defp ensure_favorites(socket) do
    case socket.assigns[:favorite_systems] do
      %MapSet{} ->
        socket

      list when is_list(list) ->
        assign(socket, :favorite_systems, MapSet.new(list))

      _ ->
        ids =
          socket.assigns[:masks]
          |> List.wrap()
          |> Enum.flat_map(&Data.list_systems(data(socket), &1.id))
          |> Enum.filter(& &1.favorite)
          |> Enum.map(& &1.solar_system_id)
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()

        put_setting(socket, :favorite_systems, MapSet.new(ids))
    end
  end

  defp with_favorites(systems, socket) do
    ids = favorite_system_ids(socket)

    Enum.map(systems, fn system ->
      %{system | favorite: MapSet.member?(ids, system.solar_system_id)}
    end)
  end

  defp favorite_system_ids(socket) do
    case socket.assigns[:favorite_systems] do
      %MapSet{} = ids -> ids
      list when is_list(list) -> MapSet.new(list)
      _ -> MapSet.new()
    end
  end

  defp assign_layouts(socket) do
    data = data(socket)
    character = socket.assigns.character
    layouts = Data.list_layouts(data, character)

    case Data.resolve_active(data, character) do
      nil ->
        socket
        |> assign(:layouts, layouts)
        |> assign(:active_layout, nil)
        |> assign_widget_positions(Data.arrangement(data, character))

      layout ->
        socket
        |> assign(:layouts, layouts)
        |> assign(:active_layout, layout.id)
        |> assign_widget_layout(layout.widgets)
    end
  end

  defp assign_widget_positions(socket, widgets) do
    positions = Map.merge(socket.assigns.widget_positions || %{}, widgets)
    assign(socket, :widget_positions, positions)
  end

  defp assign_widget_layout(socket, widgets) do
    widgets = Map.merge(Ztripwire.Layouts.default_widgets(), widgets || %{})

    Enum.reduce(@widgets, socket, fn {key, assign_key}, socket ->
      widget = Map.get(widgets, key, %{})

      socket
      |> assign(:widget_positions, Map.put(socket.assigns.widget_positions, key, widget))
      |> assign(assign_key, Map.get(widget, "visible", true))
    end)
  end

  defp clear_active_layout(socket) do
    if socket.assigns[:active_layout] do
      {_result, data} = Data.clear_active(data(socket), socket.assigns.character)
      socket |> put_data(data) |> assign(:active_layout, nil)
    else
      socket
    end
  end

  defp save_arrangement(socket, widgets, active_id) do
    case Data.put_arrangement(data(socket), socket.assigns.character, widgets, active_id) do
      {{:ok, _}, data} ->
        put_data(socket, data)

      {{:error, changeset}, _data} ->
        Ztripwire.Log.error(%{
          event: "user_layout_update_failed",
          action: "save",
          character_id: socket.assigns.character.id,
          active_layout: inspect(active_id),
          error: Ztripwire.Log.error_from(changeset)
        })

        socket
    end
  end

  defp toggle_favorite_leaves(socket) do
    show? = not socket.assigns[:show_favorites]
    before_leaves = socket.assigns[:favorite_leaves] || []
    socket = put_setting(socket, :show_favorites, show?)

    socket =
      case socket.assigns[:map] do
        nil ->
          socket
          |> assign(:favorite_leaves, [])
          |> assign(:favorite_reason, nil)

        _map ->
          apply_tree_layout(socket, socket.assigns[:map_layout] || "top")
      end

    socket = center_favorite_layout(socket, before_leaves)

    cond do
      not show? -> socket
      socket.assigns[:favorite_leaves] != [] -> socket
      true -> put_flash(socket, :info, favorite_message(socket.assigns[:favorite_reason]))
    end
  end

  defp center_favorite_layout(socket, before_leaves) do
    leaves = socket.assigns[:favorite_leaves] || []
    home_id = home_root_id(socket.assigns[:systems] || [], socket.assigns[:map])

    if leaves != before_leaves and not is_nil(home_id) do
      push_event(socket, "center-home", %{id: home_id})
    else
      socket
    end
  end

  defp favorite_message(:no_favorites), do: "No favorites to show"
  defp favorite_message(:no_gates), do: "Gate routes need the SDE gate data"
  defp favorite_message(:no_anchor), do: "No known-space system on this chain for favorite routes"
  defp favorite_message(:on_chain), do: "Favorites are already on this chain"
  defp favorite_message(_reason), do: "No gate route from this chain to your favorites"

  defp pan_systems(socket) do
    (socket.assigns[:systems] || []) ++
      Enum.map(socket.assigns[:favorite_leaves] || [], & &1.system)
  end

  defp put_setting(socket, key, value) do
    case Data.put_setting(data(socket), socket.assigns.character, key, value) do
      {{:ok, _}, data} ->
        put_data(socket, data) |> assign(key, value)

      {{:error, changeset}, _data} ->
        Ztripwire.Log.error(%{
          event: "user_settings_update_failed",
          character_id: socket.assigns.character.id,
          key: key,
          value: inspect(value),
          error: Ztripwire.Log.error_from(changeset)
        })

        socket
    end
  end

  defp put_settings(socket, attrs) do
    case Data.put_settings(data(socket), socket.assigns.character, attrs) do
      {{:ok, _}, data} ->
        put_data(socket, data) |> assign(attrs)

      {{:error, changeset}, _data} ->
        Ztripwire.Log.error(%{
          event: "user_settings_update_failed",
          character_id: socket.assigns.character.id,
          key: attrs |> Map.keys() |> Enum.join(","),
          value: inspect(attrs),
          error: Ztripwire.Log.error_from(changeset)
        })

        socket
    end
  end

  defp map_zoom(socket), do: Mapping.zoom_for_scale(socket.assigns[:map_scale])

  defp parse_int(value, default, min, max) do
    case Integer.parse(to_string(value || "")) do
      {n, ""} -> n |> max(min) |> min(max)
      _ -> default
    end
  end

  defp provision(socket, character, session) do
    characters = session_characters(session, character)

    case ensure_character_masks(character, characters) do
      {:ok, default_mask} ->
        masks = Masks.list_masks_for_characters(characters)
        mask = restore_mask(default_mask, session, masks)

        case mount_map(socket, mask) do
          {:ok, map, socket} ->
            {:ok, provision_chain(socket, character, characters, masks, mask, map)}

          {:error, reason} ->
            provision_error(socket, character, reason)
        end

      {:error, reason} ->
        provision_error(socket, character, reason)
    end
  end

  defp provision_chain(socket, character, characters, masks, mask, map) do
    admin_masks = admin_masks_for(character)
    settings = Settings.assigns(character)

    socket =
      socket
      |> assign(:current_user, %{id: character.eve_id, name: character.name})
      |> assign(:character, character)
      |> assign(:characters, characters)
      |> assign(:mask, mask)
      |> assign(:masks, masks)
      |> assign(:admin_masks, admin_masks)
      |> assign_mask_corporations()
      |> assign(:corporations, Accounts.list_corporations())
      |> assign(:new_mask_open, false)
      |> assign(:mask_errors, [])
      |> assign(:map, map)
      |> assign(:maps, Data.list_maps_for_mask(data(socket), mask.id))
      |> assign_topbar_defaults()
      |> assign(settings)
      |> ensure_favorites()
      |> assign_layouts()

    socket = reconcile_chain(socket, map)

    socket
    |> assign(:systems, chain_systems(socket, map))
    |> assign(:connections, Data.list_connections_with_endpoints(data(socket), map.mask_id))
    |> apply_tree_layout(settings.map_layout)
    |> assign_blank_view()
    |> assign(:demo?, false)
    |> assign_claim_admin(character)
    |> assign_branding()
    |> assign(:sso_configured?, Ztripwire.SSO.configured?())
    |> subscribe_to_mask(map.mask_id)
    |> schedule_topbar_load()
    |> schedule_thera_load()
    |> schedule_chart_refresh()
  end

  defp provision_error(socket, character, reason) do
    Ztripwire.Log.error(%{
      event: "provision_failed",
      character_id: character.id,
      error: Ztripwire.Log.error_from(reason)
    })

    socket =
      socket
      |> put_flash(:error, "Could not load your chain, try again")
      |> redirect(to: "/")

    {:error, socket}
  end

  defp assign_blank_view(socket) do
    socket
    |> assign(:selected_system_id, nil)
    |> assign(:selected_solar_system_id, nil)
    |> assign(:selected_system_name, nil)
    |> assign(:chart_system, nil)
    |> assign(:system_suggestions, [])
    |> assign(:signatures, [])
    |> assign(:comments, [])
    |> autoselect_first_system()
    |> assign(:stale_ids, [])
    |> assign(:stale_system_id, nil)
    |> assign(:settings_open, false)
    |> assign(:settings_tab, "account")
    |> assign(:sig_modal_open, false)
    |> assign(:sig_edit_id, nil)
    |> assign(:sig_form, SigParser.default_form())
    |> assign(:sig_errors, [])
    |> assign(:sig_modal_target_id, nil)
    |> assign(:sig_modal_target_name, nil)
    |> assign(:kill_stream, [])
  end

  defp assign_selection_reset(socket) do
    socket
    |> assign(:system_search, "")
    |> assign(:system_suggestions, [])
    |> assign(:signatures, [])
    |> assign(:comments, [])
    |> assign(:system_info, nil)
    |> assign(:chart_data, empty_chart_data(socket.assigns[:chart_range] || "24h"))
    |> assign(:kill_stream, [])
    |> assign(:stale_ids, [])
    |> assign(:stale_system_id, nil)
  end

  defp restore_mask(default, session, masks) do
    case ZtripwireWeb.SessionUser.mask_id(session) do
      nil -> default
      id -> Enum.find(masks, &(&1.id == id)) || default
    end
  end

  defp ensure_character_masks(character, characters) do
    case Masks.ensure_personal_mask(character) do
      {:ok, mask} ->
        _ = Masks.add_membership(mask, character)

        Enum.each(Enum.uniq_by([character | characters], & &1.id), fn entry ->
          _ = Masks.ensure_corporation_mask(entry)
          _ = Masks.ensure_alliance_mask(entry)
        end)

        {:ok, mask}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp mount_map(socket, mask) do
    case Data.list_maps_for_mask(data(socket), mask.id) do
      [map | _] ->
        {:ok, map, socket}

      [] ->
        case Data.create_map(data(socket), %{name: "Home", mask_id: mask.id}) do
          {{:ok, map}, data} -> {:ok, map, put_data(socket, data)}
          {{:error, reason}, _data} -> {:error, reason}
        end
    end
  end

  defp personal_map(socket, mask) do
    case Data.list_maps_for_mask(data(socket), mask.id) do
      [map | _] ->
        {map, socket}

      [] ->
        case Data.create_map(data(socket), %{name: "Home", mask_id: mask.id}) do
          {{:ok, map}, data} -> {map, put_data(socket, data)}
          _ -> {nil, socket}
        end
    end
  end

  defp map_for_mask(socket, mask) do
    personal_map(socket, mask)
  end

  defp assign_active_map(socket, nil), do: socket

  defp assign_active_map(socket, map) do
    unless demo?(socket) do
      if socket.assigns[:map] do
        unsubscribe_from_mask(socket.assigns.map.mask_id)
      end

      _ = subscribe_to_mask(socket, map.mask_id)
    end

    systems = chain_systems(socket, map)

    socket
    |> assign(:map, map)
    |> assign(:systems, systems)
    |> assign(:connections, Data.list_connections_with_endpoints(data(socket), map.mask_id))
    |> refresh_map_favorites()
    |> apply_tree_layout_with_home(socket.assigns[:map_layout] || "top", map)
    |> assign(:selected_system_id, nil)
    |> assign(:selected_solar_system_id, nil)
    |> assign(:selected_system_name, nil)
    |> assign(:chart_system, nil)
    |> assign(:system_suggestions, [])
    |> assign(:signatures, [])
    |> assign(:comments, [])
    |> assign(:undo, %{})
    |> assign(:redo, %{})
    |> patch_to_preferred(systems)
    |> update_viewer_targets()
    |> refresh_occupants()
    |> reset_view_pan(map)
  end

  defp replacement_map(socket, mask) do
    case Data.list_maps_for_mask(data(socket), mask.id) do
      [map | _] -> {map, socket}
      [] -> default_map(socket, mask)
    end
  end

  defp default_map(%{assigns: %{demo?: true}} = socket, mask) do
    {data, map} = Demo.reset_map(data(socket), mask.id)
    {map, put_data(socket, data)}
  end

  defp default_map(socket, mask), do: personal_map(socket, mask)

  defp after_map_replaced(%{assigns: %{demo?: true}} = socket) do
    refresh_occupants(socket)
  end

  defp after_map_replaced(socket), do: socket

  defp restart_pollers_for(%{assigns: %{mask: mask, demo?: demo?}} = socket, primary?) do
    if primary? and not demo? and mask.kind == "personal" do
      Enum.each(socket.assigns[:characters] || [], fn character ->
        if Tracking.tracking?(character) do
          _ = Tracking.stop_poller(character)
          _ = Tracking.ensure_poller(character)
        end
      end)
    end

    socket
  end

  defp switch_character(socket, character) do
    case ensure_character_masks(character, socket.assigns.characters) do
      {:ok, mask} ->
        switch_character_to(socket, character, mask)

      {:error, reason} ->
        Ztripwire.Log.error(%{
          event: "character_switch_failed",
          character_id: character.id,
          error: Ztripwire.Log.error_from(reason)
        })

        put_flash(socket, :error, "Could not switch character, try again")
    end
  end

  defp switch_character_to(socket, character, mask) do
    {map, socket} = personal_map(socket, mask)
    settings = Settings.assigns(character)
    claim_admin_modal? = socket.assigns[:claim_admin_modal?]

    Phoenix.PubSub.unsubscribe(
      Ztripwire.PubSub,
      Ztripwire.Tracking.mask_topic(socket.assigns.map.mask_id)
    )

    Phoenix.PubSub.subscribe(Ztripwire.PubSub, Ztripwire.Tracking.mask_topic(map.mask_id))

    socket
    |> assign(:character, character)
    |> assign(:current_user, %{id: character.eve_id, name: character.name})
    |> assign(settings)
    |> assign(:mask, mask)
    |> assign(:masks, Masks.list_masks_for_characters(socket.assigns.characters))
    |> assign(:admin_masks, admin_masks_for(character))
    |> assign_mask_corporations()
    |> assign(:corporations, Accounts.list_corporations())
    |> ensure_favorites()
    |> assign(:map, map)
    |> assign(:maps, Data.list_maps_for_mask(data(socket), mask.id))
    |> assign_layouts()
    |> apply_tree_layout_with_home(settings.map_layout, map)
    |> assign(:selected_system_id, nil)
    |> assign(:selected_solar_system_id, nil)
    |> assign(:selected_system_name, nil)
    |> assign(:chart_system, nil)
    |> assign(:undo, %{})
    |> assign(:redo, %{})
    |> assign(:system_suggestions, [])
    |> assign(:signatures, [])
    |> assign(:comments, [])
    |> assign(:system_info, nil)
    |> assign(:chart_data, empty_chart_data(settings[:chart_range] || "24h"))
    |> assign(:kill_stream, [])
    |> assign(:stale_ids, [])
    |> assign(:stale_system_id, nil)
    |> assign(:presences, %{})
    |> assign(:known_space_locations, %{})
    |> assign(:character_system_ids, MapSet.new())
    |> assign_claim_admin(character)
    |> assign(:claim_admin_modal?, claim_admin_modal?)
    |> ensure_character_pollers()
    |> schedule_thera_load()
    |> request_topbar_data()
    |> patch_to_preferred(chain_systems(socket, map))
    |> update_viewer_targets()
    |> refresh_occupants()
  end

  defp selected_system(%{assigns: %{selected_system_id: nil}}), do: nil

  defp selected_system(%{assigns: %{selected_system_id: id}} = socket) do
    Data.get_system(data(socket), id)
  end

  defp selected_system_name(systems, id) do
    case Enum.find(systems, &(&1.id == id)) do
      %{name: name} -> name
      nil -> nil
    end
  end

  defp signature_target(socket) do
    case sig_modal_target_system(socket) || selected_system(socket) do
      %{} = system ->
        {:ok, system, false}

      nil ->
        case chart_chain_system(socket) do
          %{} = system -> {:ok, system, false}
          nil -> chart_signature_target(socket)
        end
    end
  end

  defp sig_modal_target_system(socket) do
    case socket.assigns[:sig_modal_target_id] do
      nil -> nil
      id -> Data.get_system(data(socket), id)
    end
  end

  defp chart_signature_target(socket) do
    case chart_promotion(socket) do
      {:ok, _chart, _parent, _jumps} -> {:ok, nil, true}
      :not_promotable -> {:error, "Select a system first"}
    end
  end

  defp chart_chain_system(socket) do
    case socket.assigns[:chart_system] do
      %{solar_system_id: solar} when is_integer(solar) ->
        Enum.find(
          socket.assigns[:systems] || [],
          &(&1.id > 0 and &1.solar_system_id == solar)
        )

      _ ->
        nil
    end
  end

  defp select_signature_system(socket, nil), do: socket

  defp select_signature_system(socket, %{id: id}) do
    if socket.assigns[:selected_system_id] == id do
      socket
    else
      select_system(socket, id)
    end
  end

  defp ensure_signature_system(socket) do
    case signature_target(socket) do
      {:ok, system, false} ->
        socket =
          if socket.assigns[:sig_modal_target_id],
            do: socket,
            else: select_signature_system(socket, system)

        {:ok, system, socket}

      {:ok, nil, true} ->
        promote_chart_system(socket)

      {:error, message} ->
        {:error, message, socket}
    end
  end

  defp chart_promotion(socket) do
    systems = socket.assigns[:systems] || []

    case socket.assigns[:chart_system] do
      %{solar_system_id: solar, name: name} = chart
      when is_integer(solar) and solar > 0 and is_binary(name) and name != "" ->
        cond do
          Enum.any?(systems, &(&1.id > 0 and &1.solar_system_id == solar)) ->
            :not_promotable

          kspace_solar?(solar) ->
            case gate_route(systems, solar) do
              {parent, jumps} -> {:ok, chart, parent, jumps}
              nil -> {:ok, chart, nil, nil}
            end

          true ->
            {:ok, chart, nil, nil}
        end

      _ ->
        :not_promotable
    end
  end

  defp gate_route(systems, solar) do
    targets =
      systems
      |> Enum.filter(&(&1.id > 0))
      |> Map.new(&{&1.solar_system_id, &1})

    if map_size(targets) == 0 or not Systems.Gates.loaded?() do
      nil
    else
      gate_walk(:queue.from_list([{solar, 0}]), MapSet.new([solar]), targets)
    end
  end

  defp gate_walk(queue, seen, targets) do
    case :queue.out(queue) do
      {:empty, _queue} ->
        nil

      {{:value, {solar, jumps}}, rest} ->
        cond do
          jumps > Ztripwire.Favorites.max() ->
            nil

          jumps > 0 and Map.has_key?(targets, solar) ->
            {Map.fetch!(targets, solar), jumps}

          true ->
            {rest, seen} =
              solar
              |> Systems.Gates.neighbors()
              |> Enum.reduce({rest, seen}, fn neighbor, {queue, visited} ->
                if MapSet.member?(visited, neighbor) do
                  {queue, visited}
                else
                  {:queue.in({neighbor, jumps + 1}, queue), MapSet.put(visited, neighbor)}
                end
              end)

            gate_walk(rest, seen, targets)
        end
    end
  end

  defp promote_chart_system(%{assigns: %{map_locked: true}} = socket),
    do: {:error, "Map is locked", socket}

  defp promote_chart_system(%{assigns: %{map: nil}} = socket),
    do: {:error, "Select a system first", socket}

  defp promote_chart_system(socket) do
    case chart_promotion(socket) do
      {:ok, chart, parent, jumps} ->
        attrs = %{solar_system_id: chart.solar_system_id, name: chart.name}
        attrs = if is_nil(parent), do: Map.put(attrs, :detached, true), else: attrs

        case Data.ensure_chain_system(data(socket), socket.assigns.map, attrs) do
          {{:ok, system, _created?}, data} ->
            socket =
              socket
              |> put_data(data)
              |> ensure_detached(system, parent)

            link_promoted_system(socket, system, parent, jumps)

          {_error, data} ->
            {:error, "Could not add #{chart.name} to the chain", put_data(socket, data)}
        end

      :not_promotable ->
        {:error, "Select a system first", socket}
    end
  end

  defp ensure_detached(socket, _system, parent) when not is_nil(parent), do: socket

  defp ensure_detached(socket, %{detached: true}, nil), do: socket

  defp ensure_detached(socket, system, nil) do
    case Data.update_system(data(socket), system, %{detached: true}) do
      {{:ok, _system}, data} -> put_data(socket, data)
      _error -> socket
    end
  end

  defp link_promoted_system(socket, system, nil, nil) do
    {:ok, system, settle_promoted_system(socket, system)}
  end

  defp link_promoted_system(socket, system, parent, jumps) do
    connection_attrs = %{
      hole_type: Mapping.gate_hole_type(),
      source: "gate",
      jumps: jumps
    }

    case Data.upsert_connection(
           data(socket),
           socket.assigns.map.mask_id,
           parent.id,
           system.id,
           connection_attrs
         ) do
      {{:ok, _connection, _created?}, data} ->
        socket =
          socket
          |> put_data(data)
          |> ensure_gate_signature(parent, system)

        {:ok, system, settle_promoted_system(socket, system)}

      {_error, data} ->
        {:error, "Could not link #{system.name} to the chain", put_data(socket, data)}
    end
  end

  defp settle_promoted_system(socket, system) do
    socket
    |> apply_tree_layout(socket.assigns[:map_layout] || "top")
    |> select_system(system.id)
  end

  defp added_flash(system, true), do: "Signature added · #{system.name} added to the chain"
  defp added_flash(_system, false), do: "Signature added"

  defp maybe_promotion_flash(socket, true, system),
    do: put_flash(socket, :info, "#{system.name} added to the chain")

  defp maybe_promotion_flash(socket, _promoted?, _system), do: socket

  defp selected_signature(socket, id) do
    case socket.assigns[:selected_system_id] do
      nil ->
        nil

      system_id ->
        socket.assigns[:signatures]
        |> List.wrap()
        |> Enum.find(fn signature ->
          signature.map_system_id == system_id and to_string(signature.id) == to_string(id)
        end)
    end
  end

  @spec collapsed_ids(Phoenix.LiveView.Socket.t()) :: [term()]
  defp collapsed_ids(socket) do
    map_id = socket.assigns[:map] && socket.assigns.map.id
    stored = Map.get(socket.assigns[:collapsed_by_map] || %{}, map_id, [])

    if is_list(stored), do: stored, else: []
  end

  @spec put_collapsed_ids(Phoenix.LiveView.Socket.t(), [term()]) :: Phoenix.LiveView.Socket.t()
  defp put_collapsed_ids(socket, ids) when is_list(ids) do
    case socket.assigns[:map] do
      nil ->
        socket

      map ->
        assign(
          socket,
          :collapsed_by_map,
          Map.put(socket.assigns[:collapsed_by_map] || %{}, map.id, ids)
        )
    end
  end

  defp drop_collapsed_map(socket, map_id) do
    assign(
      socket,
      :collapsed_by_map,
      Map.delete(socket.assigns[:collapsed_by_map] || %{}, map_id)
    )
  end

  defp hidden_system_ids(socket) do
    systems = socket.assigns[:systems] || []
    connections = socket.assigns[:connections] || []
    root_id = Mapping.chain_home_id(systems, socket.assigns[:map])

    Mapping.collapse_hidden_ids(systems, connections, collapsed_ids(socket), root_id: root_id)
  end

  defp expand_hidden_selection(socket, system_id) do
    if MapSet.member?(hidden_system_ids(socket), system_id) do
      put_collapsed_ids(socket, [])
    else
      socket
    end
  end

  defp toggle_collapse(socket, system_id) do
    if Enum.any?(socket.assigns[:systems] || [], &(&1.id == system_id)) do
      collapsed = collapsed_ids(socket)

      collapsed =
        if system_id in collapsed do
          List.delete(collapsed, system_id)
        else
          [system_id | collapsed]
        end

      put_collapsed_ids(socket, collapsed)
    else
      socket
    end
  end

  defp select_system(socket, system_id) do
    chart_system =
      Enum.find(socket.assigns.systems, &(&1.id == system_id)) ||
        Data.get_system(data(socket), system_id)

    with %{mask_id: mask_id} <- chart_system,
         true <- is_nil(socket.assigns[:map]) or mask_id == socket.assigns.map.mask_id do
      socket =
        socket
        |> assign_selection_reset()
        |> assign(:selected_system_id, system_id)
        |> assign(:selected_solar_system_id, positive_solar(chart_system))
        |> assign(:selected_system_name, selected_system_name(socket.assigns.systems, system_id))
        |> assign(:chart_system, chart_system)
        |> assign(:signatures, Data.list_signatures(data(socket), system_id))
        |> assign(:comments, Data.list_comments(data(socket), system_id))

      schedule_system_detail(socket, chart_system)
    else
      _ -> socket
    end
  end

  defp select_gate_system(socket, solar_system_id, opts \\ []) do
    case Enum.find(
           socket.assigns[:systems] || [],
           &(not &1.unknown and &1.id > 0 and &1.solar_system_id == solar_system_id)
         ) do
      %{id: id, name: name} ->
        socket = select_system(socket, id)

        if Keyword.get(opts, :patch, true) do
          push_patch(socket, to: ~p"/#{name}")
        else
          socket
        end

      nil ->
        system =
          Systems.Catalog.get(solar_system_id) ||
            Enum.find(socket.assigns[:systems] || [], &(&1.solar_system_id == solar_system_id))

        case system do
          %{name: name} = system ->
            socket =
              socket
              |> assign_selection_reset()
              |> assign(:chart_system, system)
              |> assign(:selected_system_id, nil)
              |> assign(:selected_solar_system_id, solar_system_id)
              |> assign(:selected_system_name, name)
              |> schedule_system_detail(system)

            if Keyword.get(opts, :patch, true) do
              push_patch(socket, to: ~p"/#{name}")
            else
              socket
            end

          nil ->
            put_flash(socket, :error, "System not found")
        end
    end
  end

  defp select_named_offchain(socket, system_name, systems) do
    lowered = String.downcase(system_name)

    case Enum.find(
           systems,
           &(String.downcase(&1.name || "") == lowered and &1.solar_system_id > 0)
         ) do
      %{solar_system_id: solar_system_id} ->
        {:noreply, select_gate_system(socket, solar_system_id, patch: false)}

      nil ->
        case Systems.Catalog.find(system_name) do
          %{solar_system_id: solar_system_id} when is_integer(solar_system_id) ->
            if chart_solar(socket.assigns[:chart_system]) == solar_system_id and
                 is_nil(socket.assigns[:selected_system_id]) do
              {:noreply, socket}
            else
              {:noreply, select_gate_system(socket, solar_system_id, patch: false)}
            end

          _ ->
            {:noreply, select_preferred(socket, systems)}
        end
    end
  end

  defp select_preferred(socket, systems) do
    case preferred_system(systems) do
      %{id: id, name: name} ->
        socket |> select_system(id) |> push_patch(to: ~p"/#{name}")

      nil ->
        push_patch(socket, to: ~p"/dashboard")
    end
  end

  defp chart_solar(%{solar_system_id: solar_system_id}), do: solar_system_id
  defp chart_solar(_), do: nil

  defp positive_solar(%{solar_system_id: solar_system_id})
       when is_integer(solar_system_id) and solar_system_id > 0,
       do: solar_system_id

  defp positive_solar(_), do: nil

  defp kspace_solar?(solar_system_id),
    do: is_integer(solar_system_id) and solar_system_id < 31_000_000

  defp toggle_favorite(socket) do
    case favorite_target(socket) do
      nil ->
        put_flash(socket, :error, "Select a system first")

      {system, solar_system_id} ->
        update_favorite(socket, system, solar_system_id)
    end
  end

  defp update_favorite(socket, system, solar_system_id) do
    ids = favorite_system_ids(socket)
    favorite? = not MapSet.member?(ids, solar_system_id)

    cond do
      favorite? and MapSet.size(ids) >= Ztripwire.Favorites.max() ->
        put_flash(socket, :error, "Favorites are limited to #{Ztripwire.Favorites.max()} systems")

      true ->
        ids =
          if favorite?,
            do: MapSet.put(ids, solar_system_id),
            else: MapSet.delete(ids, solar_system_id)

        socket
        |> write_favorite(system, favorite?, ids)
        |> refresh_favorites()
    end
  end

  defp write_favorite(socket, nil, _favorite?, ids),
    do: put_setting(socket, :favorite_systems, ids)

  defp write_favorite(socket, %{unknown: false} = system, favorite?, ids) do
    case Data.update_system(data(socket), system, %{favorite: favorite?}) do
      {{:ok, _}, data} ->
        socket |> put_data(data) |> put_setting(:favorite_systems, ids)

      {{:error, changeset}, data} ->
        flash_changeset_errors(put_data(socket, data), changeset)
    end
  end

  defp write_favorite(socket, _system, _favorite?, _ids), do: socket

  defp favorite_target(socket) do
    case selected_system(socket) do
      %{solar_system_id: solar_system_id} = system when is_integer(solar_system_id) ->
        {system, solar_system_id}

      _ ->
        case socket.assigns[:chart_system] do
          %{solar_system_id: solar_system_id} when is_integer(solar_system_id) ->
            {nil, solar_system_id}

          _ ->
            nil
        end
    end
  end

  defp refresh_favorites(%{assigns: %{map: nil}} = socket), do: socket

  defp refresh_favorites(socket) do
    socket = assign(socket, :systems, chain_systems(socket))

    if socket.assigns[:show_favorites] or socket.assigns[:include_thera] or
         socket.assigns[:show_all] do
      apply_tree_layout(socket, socket.assigns[:map_layout] || "top")
    else
      socket
    end
  end

  defp save_map_settings(socket, params) do
    map = socket.assigns.map
    name = params["name"] |> to_string() |> String.trim()
    home_input = params["home"] |> to_string() |> String.trim()
    include_thera = params["include_thera"] in ["true", "on", "1"]
    show_all = params["show_all"] in ["true", "on", "1"]

    with {:ok, home_solar, home_name} <- resolve_home_input(socket, home_input) do
      case Data.update_map(data(socket), map, %{
             name: name,
             home_solar_system_id: home_solar,
             home_name: home_name
           }) do
        {{:ok, updated}, data} ->
          socket = put_data(socket, data)
          socket = put_setting(socket, :include_thera, include_thera)
          socket = put_setting(socket, :show_all, show_all)

          socket =
            socket
            |> assign(:map, updated)

          socket =
            case home_solar do
              nil -> socket
              solar -> ensure_home_node(socket, updated, solar, home_name)
            end

          socket = sync_thera_links(socket, updated, include_thera)

          socket =
            socket
            |> apply_tree_layout_with_home(socket.assigns.map_layout || "top", updated)
            |> assign(:map_modal_open, false)
            |> assign(:map_errors, [])
            |> assign(:maps, Data.list_maps_for_mask(data(socket), socket.assigns.mask.id))

          socket =
            if show_all do
              request_topbar_data(socket)
            else
              assign(socket, :known_space_locations, %{})
            end

          zoom = map_zoom(socket)
          {x, y} = Mapping.home_center(pan_systems(socket), socket.assigns.map, zoom)

          socket
          |> push_event("reset-pan", %{x: x, y: y, zoom: zoom})
          |> put_flash(:info, "Map saved")

        {{:error, %Ecto.Changeset{} = changeset}, data} ->
          socket |> put_data(data) |> assign(:map_errors, changeset_errors(changeset))

        {{:error, _}, data} ->
          socket |> put_data(data) |> assign(:map_errors, ["Could not save map settings"])
      end
    else
      {:error, message} when is_binary(message) ->
        assign(socket, :map_errors, [message])
    end
  end

  defp resolve_home_input(_socket, ""), do: {:ok, nil, nil}

  defp resolve_home_input(%{assigns: %{demo?: true}} = socket, input) do
    systems = Demo.list_systems(data(socket), socket.assigns.mask.id)

    resolve_home(input, systems,
      match_alias?: true,
      on_unknown_solar: fn solar ->
        case Systems.Catalog.get(solar) do
          %{name: name} -> {:ok, solar, name}
          _ -> home_not_found(input)
        end
      end,
      on_unknown_name: fn ->
        case Systems.Catalog.find(input) do
          %{solar_system_id: solar} -> {:ok, solar, input}
          nil -> home_not_found(input)
        end
      end
    )
  end

  defp resolve_home_input(socket, input) do
    systems = socket.assigns.systems || []

    resolve_home(input, systems,
      match_alias?: false,
      on_unknown_solar: fn solar ->
        case ESI.get_system(solar) do
          {:ok, %{"name" => name}} -> {:ok, solar, name}
          _ -> home_not_found(input)
        end
      end,
      on_unknown_name: fn ->
        case Systems.Catalog.find(input) do
          %{solar_system_id: solar} ->
            {:ok, solar, input}

          nil ->
            case ESI.resolve_system_id(input) do
              {:ok, solar} -> {:ok, solar, input}
              :error -> home_not_found(input)
            end
        end
      end
    )
  end

  defp resolve_home(input, systems, opts) do
    case Integer.parse(input) do
      {solar, ""} ->
        case Enum.find(systems, &(&1.solar_system_id == solar)) do
          %{name: name} -> {:ok, solar, name}
          nil -> opts[:on_unknown_solar].(solar)
        end

      _ ->
        lowered = String.downcase(input)

        case Enum.find(systems, &name_matches?(&1, lowered, opts[:match_alias?])) do
          %{name: name, solar_system_id: solar} -> {:ok, solar, name}
          nil -> opts[:on_unknown_name].()
        end
    end
  end

  defp name_matches?(system, lowered, true) do
    String.downcase(system.name || "") == lowered or
      String.downcase(system.alias || "") == lowered
  end

  defp name_matches?(system, lowered, false) do
    String.downcase(system.name || "") == lowered
  end

  defp home_not_found(input), do: {:error, "Home system not found: #{input}"}

  defp ensure_home_node(socket, map, solar, name) do
    case Enum.find(Data.list_systems(data(socket), map.mask_id), &(&1.solar_system_id == solar)) do
      %{id: id} ->
        {{:ok, _}, data} = Data.unhide_systems(data(socket), [id])
        put_data(socket, data)

      nil ->
        create_home_node(socket, map, solar, name)
    end
  end

  defp create_home_node(%{assigns: %{demo?: true}} = socket, map, solar, name) do
    attrs = %{solar_system_id: solar, name: name || "System #{solar}"}

    case Data.ensure_chain_system(data(socket), map, attrs) do
      {{:ok, system, _}, data} ->
        {{:ok, _}, data} = Data.unhide_systems(data, [system.id])
        put_data(socket, data)

      {_error, data} ->
        put_data(socket, data)
    end
  end

  defp create_home_node(socket, map, solar, name) do
    resolved_name = name || "System #{solar}"

    attrs =
      case ESI.get_system(solar) do
        {:ok, body} when is_map(body) ->
          %{
            solar_system_id: solar,
            name: body["name"] || resolved_name,
            security: body["security_status"]
          }

        _ ->
          %{solar_system_id: solar, name: resolved_name}
      end

    case Data.ensure_chain_system(data(socket), map, attrs) do
      {{:ok, system, _}, data} ->
        {{:ok, _}, data} = Data.unhide_systems(data, [system.id])
        put_data(socket, data)

      {_error, data} ->
        put_data(socket, data)
    end
  end

  defp sync_thera_links(%{assigns: %{demo?: true}} = socket, _map, true) do
    entries = Ztripwire.Demo.EVEScout.entries()
    links = Ztripwire.EVEScout.thera_links(entries)

    socket
    |> assign(:thera_entries, entries)
    |> put_flash(:info, "Loaded #{length(links)} EVE-Scout Thera links (demo)")
  end

  defp sync_thera_links(%{assigns: %{demo?: true}} = socket, _map, false) do
    assign(socket, :thera_entries, [])
  end

  defp sync_thera_links(socket, _map, true) do
    case Ztripwire.EVEScout.signatures() do
      {:ok, entries} ->
        links = Ztripwire.EVEScout.thera_links(entries)
        socket = assign(socket, :thera_entries, entries)

        if links == [] do
          put_flash(socket, :info, "No EVE-Scout Thera signatures are available right now")
        else
          put_flash(socket, :info, "Loaded #{length(links)} EVE-Scout Thera links")
        end

      {:error, _reason} ->
        socket
        |> assign(:thera_entries, [])
        |> put_flash(:error, "EVE-Scout is unavailable")
    end
  end

  defp sync_thera_links(socket, map, false) do
    _ = Ztripwire.Mapping.clear_escout_links(map.mask_id)
    assign(socket, :thera_entries, [])
  end

  defp maybe_match_flash(socket, 0, updated),
    do: put_flash(socket, :info, "All #{updated} signatures match")

  defp maybe_match_flash(socket, _added, _updated), do: socket

  defp sync_map_hole_type(socket, system, old_code, new_code) do
    case new_code do
      nil ->
        socket

      _code ->
        {_result, data} =
          Data.sync_signature_to_connections(
            data(socket),
            socket.assigns.map,
            system,
            old_code,
            new_code
          )

        socket = put_data(socket, data)

        unless demo?(socket) do
          Ztripwire.Tracking.broadcast_map_update(socket.assigns.map.mask_id)
        end

        assign(
          socket,
          :connections,
          Data.list_connections_with_endpoints(data(socket), socket.assigns.map.mask_id)
        )
    end
  end

  defp sig_hole_code(%{site_type: "wormhole", type_name: name}), do: SigParser.wormhole_code(name)
  defp sig_hole_code(_), do: nil

  defp ensure_signature_id(attrs, socket, system, existing) do
    cond do
      attrs[:sig_id] not in [nil, ""] ->
        attrs

      existing && (existing.site_type == "gate" or attrs[:site_type] == "gate") ->
        Map.put(attrs, :sig_id, existing.sig_id)

      attrs[:site_type] == "gate" ->
        Map.put(attrs, :sig_id, next_gate_id(socket, system))

      true ->
        attrs
    end
  end

  defp next_gate_id(socket, system) do
    used =
      data(socket)
      |> Data.list_signatures(system.id)
      |> Enum.map(& &1.sig_id)
      |> MapSet.new()

    number =
      Enum.find(1..999, fn number ->
        not MapSet.member?(used, gate_signature_id(number))
      end) || 1

    gate_signature_id(number)
  end

  defp gate_signature_id(number), do: "GATE-" <> Integer.to_string(number)

  defp ensure_gate_signature(socket, source, target) do
    if gate_signature_exists?(socket, source, target) do
      socket
    else
      create_gate_signature(socket, source, target)
    end
  end

  defp gate_signature_exists?(socket, source, target) do
    name = String.downcase(target.name || "")

    data(socket)
    |> Data.list_signatures(source.id)
    |> Enum.any?(&(&1.site_type == "gate" and String.downcase(&1.type_name || "") == name))
  end

  defp create_gate_signature(socket, source, target) do
    case socket.assigns[:character] do
      %{} = character ->
        attrs = %{
          sig_id: next_gate_id(socket, source),
          kind: "signature",
          site_type: "gate",
          type_name: target.name
        }

        case Data.create_signature(data(socket), source, attrs, character) do
          {{:ok, _signature}, data} -> put_data(socket, data)
          {_error, data} -> put_data(socket, data)
        end

      _ ->
        socket
    end
  end

  defp ensure_pasted_wormhole_side(socket, source_system, sig_id, target) do
    source =
      data(socket)
      |> Data.list_signatures(source_system.id)
      |> Enum.find(&(&1.sig_id == sig_id))

    ensure_wormhole_side(socket, source, target)
  end

  defp ensure_wormhole_side(socket, %{site_type: "wormhole"} = source, target) do
    request = %{
      code: sig_hole_code(source),
      sig_id: source.sig_id,
      life_length: source.life_length,
      inserted_at: source.inserted_at,
      expires_at: source.expires_at
    }

    case Data.ensure_wormhole_signature(data(socket), target, request, socket.assigns[:character]) do
      {{:ok, _signature}, data} -> put_data(socket, data)
      {_error, data} -> put_data(socket, data)
    end
  end

  defp ensure_wormhole_side(socket, _source, _target), do: socket

  defp signature_attrs(params, existing \\ nil) do
    params =
      if params["site_type"] == "wormhole" do
        Map.put(
          params,
          "type_name",
          SigParser.join_wormhole(params["type_name"], params["wormhole_code"])
        )
      else
        params
      end

    now = NaiveDateTime.utc_now() |> NaiveDateTime.truncate(:second)
    attrs = SigParser.attrs_from_params(params)
    inserted_at = attrs[:inserted_at] || (existing && existing.inserted_at) || now

    attrs
    |> Map.put(:inserted_at, inserted_at)
    |> Map.put(:expires_at, expires_at_for_attrs(params, attrs, inserted_at))
  end

  defp expires_at_for_attrs(%{"site_type" => "gate"}, _attrs, _inserted_at), do: nil

  defp expires_at_for_attrs(params, attrs, inserted_at),
    do: SigParser.expires_at_for(params["life_status"], attrs[:life_length], inserted_at)

  defp deleted_flash([]), do: "No signatures deleted"
  defp deleted_flash([_]), do: "Deleted 1 signature"
  defp deleted_flash(deleted), do: "Deleted #{length(deleted)} signatures"

  defp signature_history_attrs(sig) do
    %{
      sig_id: sig.sig_id,
      kind: sig.kind,
      type_name: sig.type_name,
      type_id: sig.type_id,
      site_type: sig.site_type,
      bookmark: sig.bookmark,
      life_length: sig.life_length,
      inserted_at: sig.inserted_at,
      expires_at: sig.expires_at,
      source: sig.source
    }
  end

  defp push_signature_history(socket, _system_id, {:batch, []}), do: socket

  defp push_signature_history(socket, system_id, {:batch, [op]}),
    do: push_signature_history(socket, system_id, op)

  defp push_signature_history(socket, system_id, op) do
    undo =
      Map.update(socket.assigns.undo, system_id, [op], &[op | Enum.take(&1, @undo_depth - 1)])

    redo = Map.delete(socket.assigns.redo, system_id)
    assign(socket, undo: undo, redo: redo)
  end

  defp apply_signature_history_step(socket, system_id, direction) do
    {from, to} = if direction == :undo, do: {:undo, :redo}, else: {:redo, :undo}

    case Map.get(socket.assigns[from], system_id, []) do
      [] ->
        socket

      [op | rest] ->
        case apply_signature_history(socket, system_id, op, direction) do
          {:ok, socket} ->
            from_map = Map.put(socket.assigns[from], system_id, rest)
            to_map = Map.update(socket.assigns[to], system_id, [op], &[op | &1])
            assign(socket, [{from, from_map}, {to, to_map}])

          {:error, socket} ->
            socket
        end
    end
  end

  defp apply_signature_history(socket, system_id, {:batch, ops}, :undo) do
    Enum.reduce_while(Enum.reverse(ops), {:ok, socket}, fn op, {:ok, acc} ->
      case apply_signature_history(acc, system_id, op, :undo) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        {:error, acc} -> {:halt, {:error, acc}}
      end
    end)
  end

  defp apply_signature_history(socket, system_id, {:batch, ops}, :redo) do
    Enum.reduce_while(ops, {:ok, socket}, fn op, {:ok, acc} ->
      case apply_signature_history(acc, system_id, op, :redo) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        {:error, acc} -> {:halt, {:error, acc}}
      end
    end)
  end

  defp apply_signature_history(socket, system_id, {:add, attrs}, :undo),
    do: delete_history_signature(socket, system_id, attrs.sig_id)

  defp apply_signature_history(socket, system_id, {:add, attrs}, :redo),
    do: create_history_signature(socket, system_id, attrs)

  defp apply_signature_history(socket, system_id, {:delete, attrs}, :undo),
    do: create_history_signature(socket, system_id, attrs)

  defp apply_signature_history(socket, system_id, {:delete, attrs}, :redo),
    do: delete_history_signature(socket, system_id, attrs.sig_id)

  defp apply_signature_history(socket, system_id, {:update, old_attrs, new_attrs}, :undo),
    do: update_history_signature(socket, system_id, old_attrs, new_attrs.sig_id)

  defp apply_signature_history(socket, system_id, {:update, old_attrs, new_attrs}, :redo),
    do: update_history_signature(socket, system_id, new_attrs, old_attrs.sig_id)

  defp delete_history_signature(socket, system_id, sig_id) do
    case find_signature_by_id(socket, system_id, sig_id) do
      nil -> {:error, put_flash(socket, :error, "Signature not found")}
      signature -> delete_signature_data(socket, signature)
    end
  end

  defp create_history_signature(socket, system_id, attrs) do
    case Data.get_system(data(socket), system_id) do
      nil ->
        {:error, put_flash(socket, :error, "Signature system not found")}

      system ->
        case Data.create_signature(data(socket), system, attrs, socket.assigns.character) do
          {{:ok, signature}, data} ->
            socket = socket |> put_data(data) |> apply_gate_link(signature)

            {{dropped, linked, hidden}, data} =
              Data.sync_map_after_signature_change(data(socket), system, [])

            socket = put_data(socket, data)
            {:ok, socket |> reload_map_from_sync(dropped, linked, hidden) |> reload_signatures()}

          {{:error, changeset}, data} ->
            {:error, socket |> put_data(data) |> flash_changeset_errors(changeset)}
        end
    end
  end

  defp update_history_signature(socket, system_id, attrs, current_sig_id) do
    with %{} = system <- Data.get_system(data(socket), system_id),
         %{} = signature <- find_signature_by_id(socket, system_id, current_sig_id) do
      case Data.update_signature(data(socket), signature, attrs, socket.assigns.character) do
        {{:ok, updated}, data} ->
          socket = put_data(socket, data)

          socket =
            sync_map_hole_type(socket, system, sig_hole_code(signature), sig_hole_code(updated))

          {:ok, socket |> reload_signatures() |> reload_map()}

        {{:error, changeset}, data} ->
          {:error, socket |> put_data(data) |> flash_changeset_errors(changeset)}
      end
    else
      _ -> {:error, put_flash(socket, :error, "Signature not found")}
    end
  end

  defp find_signature_by_id(socket, system_id, sig_id) do
    data(socket)
    |> Data.list_signatures(system_id)
    |> Enum.find(&(&1.sig_id == sig_id))
  end

  defp delete_signature_data(socket, signature) do
    case Data.get_system(data(socket), signature.map_system_id) do
      nil ->
        {:error, put_flash(socket, :error, "Signature not found")}

      system ->
        case Data.delete_signature(data(socket), signature, socket.assigns.character) do
          {{:ok, deleted}, data} ->
            {{dropped, linked, hidden}, data} =
              Data.sync_map_after_signature_change(data, system, [deleted])

            socket = put_data(socket, data)
            {:ok, socket |> reload_map_from_sync(dropped, linked, hidden) |> reload_signatures()}

          {{:error, _changeset}, data} ->
            {:error, put_data(socket, data)}
        end
    end
  end

  defp signature_diff_ops(before_sigs, after_sigs) do
    before_by_id = Map.new(before_sigs, &{&1.sig_id, &1})
    after_by_id = Map.new(after_sigs, &{&1.sig_id, &1})

    added =
      for {id, sig} <- after_by_id, not Map.has_key?(before_by_id, id) do
        {:add, signature_history_attrs(sig)}
      end

    deleted =
      for {id, sig} <- before_by_id, not Map.has_key?(after_by_id, id) do
        {:delete, signature_history_attrs(sig)}
      end

    updated =
      for {id, sig} <- after_by_id,
          old = Map.get(before_by_id, id),
          old != nil,
          signature_history_attrs(old) != signature_history_attrs(sig) do
        {:update, signature_history_attrs(old), signature_history_attrs(sig)}
      end

    added ++ deleted ++ updated
  end

  defp clear_sig_modal_target(socket) do
    socket
    |> assign(:sig_modal_target_id, nil)
    |> assign(:sig_modal_target_name, nil)
  end

  defp open_unknown_signature(socket, system, signature_id) do
    if socket.assigns[:map_locked] do
      put_flash(socket, :error, "Map is locked")
    else
      case signature_id && Data.get_signature(data(socket), signature_id) do
        %{} = signature ->
          target = Data.get_system(data(socket), signature.map_system_id) || system
          open_signature_edit(socket, signature, target)

        _ ->
          open_signature_add(socket, connection_peer(socket, system) || system)
      end
    end
  end

  defp open_signature_add(socket, target \\ nil) do
    system = target || selected_system(socket)

    socket =
      socket
      |> assign(:sig_modal_open, true)
      |> assign(:map_modal_open, false)
      |> assign(:sig_edit_id, nil)
      |> assign(:sig_errors, [])
      |> assign(:sig_modal_target_id, target && target.id)
      |> assign(:sig_modal_target_name, target && target.name)

    assign(socket, :sig_form, sig_form_for(socket, system, nil))
  end

  defp open_signature_edit(socket, signature, target \\ nil) do
    system = target || selected_system(socket)

    socket =
      socket
      |> assign(:sig_modal_open, true)
      |> assign(:map_modal_open, false)
      |> assign(:sig_edit_id, signature.id)
      |> assign(:sig_errors, [])
      |> assign(:sig_modal_target_id, target && target.id)
      |> assign(:sig_modal_target_name, target && target.name)

    assign(socket, :sig_form, sig_form_for(socket, system, signature))
  end

  defp sig_form_for(socket, system, sig) do
    base = if sig, do: SigParser.form_from(sig), else: SigParser.default_form()

    {prefix, number} =
      if sig && sig.site_type == "gate" do
        {"", ""}
      else
        SigParser.split_id(base["sig_id"])
      end

    life_length = parse_integer(base["life_length"]) || SigParser.default_life_length()
    {days, hours, minutes} = SigParser.length_parts(life_length)
    {connection, far} = sig_connection_for(socket, system, sig)
    {name, code} = if sig, do: SigParser.split_wormhole(sig.type_name), else: {"", ""}
    paired = if sig, do: sig_pair(socket, far, sig), else: nil

    {other_prefix, other_number} =
      if paired, do: SigParser.split_id(paired.sig_id), else: {"", ""}

    {other_name, other_code} =
      if paired, do: SigParser.split_wormhole(paired.type_name), else: {"", ""}

    base
    |> Map.merge(%{
      "site_type" => base["site_type"] || "unknown",
      "type_name" => name,
      "wormhole_code" => code,
      "prefix" => prefix,
      "number" => number,
      "days" => Integer.to_string(days),
      "hours" => Integer.to_string(hours),
      "minutes" => Integer.to_string(minutes),
      "life_status" =>
        (connection && connection.time_status) ||
          (sig && SigParser.signature_life_status(sig)) || "stable",
      "mass_status" => (connection && connection.mass_status) || "stable",
      "leads_to" => if(far, do: far.name || "", else: ""),
      "other_prefix" => other_prefix,
      "other_number" => other_number,
      "other_type_name" => other_name,
      "other_wormhole_code" => other_code
    })
    |> refresh_quick_types(socket)
  end

  defp autofill_wormhole(form, previous, params) do
    form
    |> autofill_code(previous, params, "wormhole_code", "other_wormhole_code")
    |> autofill_code(previous, params, "other_wormhole_code", "wormhole_code")
  end

  defp autofill_code(form, previous, params, key, mirror_key) do
    value = form[key] |> to_string() |> String.trim() |> String.upcase()
    previous_value = previous[key] |> to_string() |> String.upcase()

    cond do
      not Map.has_key?(params, key) ->
        form

      value == "" or value == previous_value ->
        Map.put(form, key, value)

      Wormholes.get(value) == nil and value != "????" ->
        Map.put(form, key, value)

      true ->
        form
        |> Map.put(key, value)
        |> Map.put(mirror_key, mirror_code(form[mirror_key], value))
        |> put_length_from_code(value)
    end
  end

  defp mirror_code(current, code) do
    current = current |> to_string() |> String.trim() |> String.upcase()

    cond do
      code == "K162" and Wormholes.get(current) != nil -> "????"
      code != "K162" and current in ["", "K162", "????"] -> "K162"
      true -> current
    end
  end

  defp put_length_from_code(form, code) do
    case Wormholes.life_seconds(code) do
      nil ->
        form

      seconds ->
        {days, hours, minutes} = SigParser.length_parts(seconds)

        Map.merge(form, %{
          "days" => Integer.to_string(days),
          "hours" => Integer.to_string(hours),
          "minutes" => Integer.to_string(minutes)
        })
    end
  end

  defp refresh_quick_types(form, socket) do
    source =
      case sig_modal_target_system(socket) || selected_system(socket) do
        %{} = system -> system
        nil -> chart_source(socket)
      end

    target = sig_leads_endpoint(socket, form["leads_to"])
    codes = Wormholes.eligible_types(source, target).from

    Map.put(form, "quick_types", if(length(codes) in 1..3, do: codes, else: []))
  end

  defp chart_source(socket) do
    case socket.assigns[:chart_system] do
      %{solar_system_id: solar} = chart
      when is_integer(solar) and solar > 0 and solar < 31_000_000 ->
        chart

      _ ->
        nil
    end
  end

  defp sig_leads_endpoint(_socket, value) when value in [nil, ""], do: nil

  defp sig_leads_endpoint(socket, value) do
    case sig_target(socket, value) do
      {:system, system} -> system
      {:class, _label, class} -> class
      {:catalog, solar, name} -> %{solar_system_id: solar, name: name}
      _ -> nil
    end
  end

  defp generic_target(value) do
    case value |> to_string() |> String.trim() |> String.downcase() do
      "class-1" -> {"Class-1", "C1"}
      "class-2" -> {"Class-2", "C2"}
      "class-3" -> {"Class-3", "C3"}
      "class-4" -> {"Class-4", "C4"}
      "class-5" -> {"Class-5", "C5"}
      "class-6" -> {"Class-6", "C6"}
      "class-13" -> {"Class-13", "C13"}
      "class-14" -> {"Class-14", "C14"}
      "class-15" -> {"Class-15", "C15"}
      "class-16" -> {"Class-16", "C16"}
      "class-17" -> {"Class-17", "C17"}
      "class-18" -> {"Class-18", "C18"}
      "high-sec" -> {"High-Sec", "HS"}
      "low-sec" -> {"Low-Sec", "LS"}
      "null-sec" -> {"Null-Sec", "NS"}
      "triglavian" -> {"Triglavian", "Trig"}
      "drifter" -> {"Drifter", "Drifter"}
      "dangerous" -> {"Dangerous", "Dangerous"}
      "unknown" -> {"Unknown", "Unknown"}
      "unknown (small)" -> {"Unknown (small)", "Unknown (small)"}
      _ -> nil
    end
  end

  defp leads_chips do
    [
      {"Class-1", "C1"},
      {"Class-2", "C2"},
      {"Class-3", "C3"},
      {"Class-4", "C4"},
      {"Class-5", "C5"},
      {"Class-6", "C6"},
      {"Class-13", "C13"},
      {"High-Sec", "HS"},
      {"Low-Sec", "LS"},
      {"Null-Sec", "NS"},
      {"Triglavian", "Trig"},
      {"Drifter", "Drifter"}
    ]
  end

  defp leads_system_options(systems, selected_id) do
    systems
    |> Enum.reject(&(&1.id == selected_id))
    |> Enum.map(& &1.name)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.sort()
  end

  defp life_choices do
    [
      {"stable", "Stable", "More than 4 hours remaining"},
      {"critical", "EOL", "End of life: less than 4 hours remaining"},
      {"<1h", "<1h", "Less than 1 hour remaining"}
    ]
  end

  defp mass_choices do
    [
      {"stable", "Stable", "More than 50% remaining"},
      {"destab", "<50%", "Less than 50% remaining"},
      {"critical", "<10%", "Less than 10% remaining"}
    ]
  end

  defp gate_system_options(nil), do: []

  defp gate_system_options(%{solar_system_id: solar}) when is_integer(solar) and solar > 0 do
    if solar < 31_000_000 and Systems.Gates.loaded?() and Systems.Catalog.loaded?() do
      solar
      |> Systems.Gates.neighbors()
      |> Enum.reject(&(&1 >= 31_000_000))
      |> Enum.map(&Systems.Catalog.get/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq_by(& &1.solar_system_id)
      |> Enum.sort_by(&String.downcase(&1.name || ""))
    else
      []
    end
  end

  defp gate_system_options(_system), do: []

  defp apply_gate_link(socket, %{site_type: "gate", type_name: name} = sig)
       when is_binary(name) and name != "" do
    with %{} = system <- Data.get_system(data(socket), sig.map_system_id),
         {:ok, target} <- gate_neighbor(system, name),
         {:ok, socket, target_system} <- ensure_gate_target(socket, system, target) do
      socket
      |> link_gate(system, target_system)
      |> apply_tree_layout(socket.assigns[:map_layout] || "top")
    else
      _ -> socket
    end
  end

  defp apply_gate_link(socket, _sig), do: socket

  defp gate_neighbor(system, name) do
    wanted = name |> to_string() |> String.trim() |> String.downcase()

    case Enum.find(gate_system_options(system), &(String.downcase(&1.name || "") == wanted)) do
      %{} = target -> {:ok, target}
      nil -> :error
    end
  end

  defp ensure_gate_target(socket, source, target) do
    case Enum.find(
           socket.assigns[:systems] || [],
           &(&1.solar_system_id == target.solar_system_id)
         ) do
      %{} = target_system ->
        {:ok, ensure_gate_detached(socket, source, target_system), target_system}

      nil ->
        attrs = %{solar_system_id: target.solar_system_id, name: target.name}
        attrs = if source.detached, do: Map.put(attrs, :detached, true), else: attrs

        case Data.ensure_chain_system(data(socket), socket.assigns.map, attrs) do
          {{:ok, target_system, _created?}, data} ->
            {:ok, put_data(socket, data), target_system}

          _error ->
            :error
        end
    end
  end

  defp ensure_gate_detached(socket, %{detached: true}, %{detached: false} = target) do
    case Data.update_system(data(socket), target, %{detached: true}) do
      {{:ok, _target}, data} -> put_data(socket, data)
      _error -> socket
    end
  end

  defp ensure_gate_detached(socket, _source, _target), do: socket

  defp link_gate(socket, source, target) do
    existing =
      Enum.find(socket.assigns[:connections] || [], fn {_connection, from, to} ->
        gate_pair?(from, to, source, target)
      end)

    case existing do
      nil ->
        create_gate_link(socket, source, target)

      {connection, _from, _to} ->
        if Mapping.gate_connection?(connection) do
          create_gate_link(socket, source, target)
        else
          socket
        end
    end
  end

  defp create_gate_link(socket, source, target) do
    attrs = %{
      hole_type: Mapping.gate_hole_type(),
      source: "gate",
      jumps: 1
    }

    case Data.upsert_connection(
           data(socket),
           socket.assigns.map.mask_id,
           source.id,
           target.id,
           attrs
         ) do
      {{:ok, _connection, _created?}, data} ->
        socket
        |> put_data(data)
        |> ensure_gate_signature(source, target)

      _error ->
        socket
    end
  end

  defp gate_pair?(from, to, source, target) do
    (from.id == source.id and to.id == target.id) or
      (from.id == target.id and to.id == source.id)
  end

  defp sig_connection(_socket, nil), do: {nil, nil}

  defp sig_connection(socket, %{id: system_id}) do
    Enum.find_value(socket.assigns.connections, {nil, nil}, fn {connection, from, to} ->
      cond do
        Mapping.gate_connection?(connection) -> nil
        connection.from_system_id == system_id -> {connection, to}
        connection.to_system_id == system_id -> {connection, from}
        true -> nil
      end
    end)
  end

  defp connection_peer(socket, system) do
    Enum.find_value(socket.assigns.connections, fn {connection, from, to} ->
      cond do
        Mapping.gate_connection?(connection) -> nil
        from.id == system.id -> to
        to.id == system.id -> from
        true -> nil
      end
    end)
  end

  defp sig_connection_for(socket, %{id: system_id} = system, sig) do
    code =
      case sig do
        %{site_type: "wormhole"} -> sig_hole_code(sig) || ""
        nil -> ""
        _ -> :any
      end

    Enum.find_value(socket.assigns.connections, fn {connection, from, to} ->
      cond do
        Mapping.gate_connection?(connection) -> nil
        connection.from_system_id != system_id and connection.to_system_id != system_id -> nil
        not sig_connection_code_match?(connection, code) -> nil
        connection.from_system_id == system_id -> {connection, to}
        true -> {connection, from}
      end
    end) || sig_connection(socket, system)
  end

  defp sig_connection_for(socket, system, _sig), do: sig_connection(socket, system)

  defp sig_connection_code_match?(_connection, :any), do: true
  defp sig_connection_code_match?(connection, ""), do: connection.hole_type in [nil, ""]

  defp sig_connection_code_match?(connection, code) do
    connection.hole_type |> to_string() |> String.trim() |> String.upcase() == code
  end

  defp sig_pair(_socket, nil, _sig), do: nil

  defp sig_pair(socket, far, sig) do
    case sig_hole_code(sig) do
      nil ->
        nil

      code ->
        data(socket)
        |> Data.list_signatures(far.id)
        |> Enum.find(&(sig_hole_code(&1) == code))
    end
  end

  defp apply_sig_links(socket, sig, params) do
    with true <- sig.site_type == "wormhole",
         %{} = system <- Data.get_system(data(socket), sig.map_system_id) do
      {connection, far} = sig_connection(socket, system)

      socket
      |> apply_signature_connection(sig, system, connection, far, params)
      |> reload_map()
      |> apply_other_side(sig, params)
    else
      _ -> socket
    end
  end

  defp sig_target(_socket, value) when value in [nil, ""], do: nil

  defp sig_target(socket, value) do
    name = value |> to_string() |> String.trim()

    cond do
      name == "" ->
        nil

      system =
          Enum.find(
            socket.assigns.systems,
            &(&1.id > 0 and String.downcase(&1.name || "") == String.downcase(name))
          ) ->
        {:system, system}

      system = Systems.Catalog.find(name) ->
        {:catalog, system.solar_system_id, system.name}

      target = generic_target(name) ->
        {:class, elem(target, 0), elem(target, 1)}

      true ->
        :invalid
    end
  end

  defp apply_signature_connection(socket, _sig, _system, nil, _far, _params), do: socket

  defp apply_signature_connection(socket, sig, system, connection, far, params) do
    mass = params["mass_status"] || connection.mass_status || "stable"
    life = params["life_status"] || connection.time_status || "stable"

    case sig_target(socket, params["leads_to"]) do
      nil ->
        update_connection_status(socket, connection, %{mass_status: mass, time_status: life})

      :invalid ->
        socket

      {:system, target} ->
        attrs =
          cond do
            far && far.id == target.id ->
              %{mass_status: mass, time_status: life}

            connection.from_system_id == system.id ->
              %{to_system_id: target.id, mass_status: mass, time_status: life}

            true ->
              %{from_system_id: target.id, mass_status: mass, time_status: life}
          end

        socket
        |> update_connection_status(connection, attrs)
        |> ensure_wormhole_side(sig, target)

      {:class, label, class} ->
        socket = relabel_far_system(socket, far, label, class)
        update_connection_status(socket, connection, %{mass_status: mass, time_status: life})

      {:catalog, solar, name} ->
        case Data.add_system_to_map(data(socket), socket.assigns.map, %{
               solar_system_id: solar,
               name: name
             }) do
          {{:ok, target}, data} ->
            socket = put_data(socket, data)

            attrs =
              if connection.from_system_id == system.id,
                do: %{to_system_id: target.id, mass_status: mass, time_status: life},
                else: %{from_system_id: target.id, mass_status: mass, time_status: life}

            socket
            |> update_connection_status(connection, attrs)
            |> ensure_wormhole_side(sig, target)

          _ ->
            socket
        end
    end
  end

  defp update_connection_status(socket, connection, attrs) do
    case Data.update_connection(data(socket), connection, attrs) do
      {{:ok, _connection}, data} -> put_data(socket, data)
      _ -> socket
    end
  end

  defp relabel_far_system(socket, %{unknown: true} = far, label, class) do
    case Data.update_system(data(socket), far, %{name: label, sys_class: class}) do
      {{:ok, _system}, data} -> socket |> put_data(data) |> reload_map()
      _ -> socket
    end
  end

  defp relabel_far_system(socket, _far, _label, _class), do: socket

  defp apply_other_side(socket, sig, params) do
    other_id = SigParser.join_id(params["other_prefix"], params["other_number"])
    system = Data.get_system(data(socket), sig.map_system_id)
    {_connection, far} = sig_connection(socket, system)

    if other_id == "" or far == nil do
      socket
    else
      other_type_name =
        SigParser.join_wormhole(params["other_type_name"], params["other_wormhole_code"])

      case sig_pair(socket, far, sig) do
        nil -> create_paired_signature(socket, far, other_id, params)
        paired -> update_paired_signature(socket, paired, other_id, other_type_name)
      end
    end
  end

  defp create_paired_signature(socket, far, other_id, params) do
    attrs =
      signature_attrs(%{
        "sig_id" => other_id,
        "kind" => "signature",
        "site_type" => "wormhole",
        "type_name" => params["other_type_name"],
        "wormhole_code" => params["other_wormhole_code"],
        "life_length" => params["life_length"],
        "life_status" => params["life_status"]
      })

    case Data.create_signature(data(socket), far, attrs, socket.assigns.character) do
      {{:ok, _signature}, data} -> put_data(socket, data)
      _ -> socket
    end
  end

  defp update_paired_signature(socket, paired, other_id, other_type_name) do
    attrs = %{
      sig_id: other_id,
      site_type: "wormhole",
      type_name: other_type_name
    }

    case Data.update_signature(data(socket), paired, attrs, socket.assigns.character) do
      {{:ok, _signature}, data} -> put_data(socket, data)
      _ -> socket
    end
  end

  defp parse_integer(value) do
    case Integer.parse(to_string(value || "")) do
      {number, _} -> number
      _ -> nil
    end
  end

  defp suggest_systems(systems, query) when is_list(systems) do
    q = query |> to_string() |> String.trim() |> String.downcase()

    if q == "" do
      []
    else
      local =
        systems
        |> Enum.reject(& &1.unknown)
        |> Enum.filter(fn s ->
          String.contains?(String.downcase(s.name || ""), q) ||
            String.contains?(String.downcase(s.alias || ""), q)
        end)

      taken = Enum.map(local, & &1.solar_system_id) |> MapSet.new()

      remote =
        Systems.Catalog.search(q, 8)
        |> Enum.reject(&MapSet.member?(taken, &1.solar_system_id))
        |> Enum.map(&Map.put(&1, :id, nil))

      Enum.take(local ++ remote, 8)
    end
  end

  defp suggest_systems(_, _), do: []

  defp reload_signatures(socket) do
    case socket.assigns.selected_system_id do
      nil -> socket
      id -> assign(socket, :signatures, Data.list_signatures(data(socket), id))
    end
  end

  defp sync_signature_map(socket, system, %{site_type: "wormhole"}) do
    {{dropped, linked, hidden}, data} =
      Data.sync_map_after_signature_change(data(socket), system, [])

    socket
    |> put_data(data)
    |> reload_map_from_sync(dropped, linked, hidden)
    |> apply_tree_layout(socket.assigns.map_layout || "top")
  end

  defp sync_signature_map(socket, _system, _signature), do: socket

  defp reload_map_from_sync(socket, dropped, linked, hidden) do
    before = MapSet.new(socket.assigns[:systems] || [], & &1.id)

    revealed? =
      case socket.assigns[:map] do
        nil -> false
        map -> not MapSet.subset?(MapSet.new(chain_systems(socket, map), & &1.id), before)
      end

    socket =
      cond do
        dropped + hidden > 0 or revealed? ->
          socket = apply_tree_layout(socket, socket.assigns.map_layout || "top")
          zoom = map_zoom(socket)
          {x, y} = Mapping.home_center(pan_systems(socket), socket.assigns.map, zoom)
          push_event(socket, "reset-pan", %{x: x, y: y, zoom: zoom})

        dropped + linked + hidden > 0 ->
          reload_map(socket)

        true ->
          socket
      end

    if dropped + linked + hidden == 0 do
      socket
    else
      sync_flash(socket, dropped, linked, hidden)
    end
  end

  defp reconcile_chain(socket, %{mask_id: mask_id}) do
    {_result, data} = Data.reconcile_mask(data(socket), mask_id)
    put_data(socket, data)
  end

  defp reconcile_chain(socket, _map), do: socket

  defp reload_map(socket) do
    map = socket.assigns.map

    socket
    |> assign(:systems, chain_systems(socket, map))
    |> assign(:connections, Data.list_connections_with_endpoints(data(socket), map.mask_id))
    |> refresh_map_favorites()
  end

  defp sync_flash(socket, dropped, linked, hidden) do
    put_flash(socket, :info, "Map updated: #{map_delta_text(dropped, linked, hidden)}")
  end

  defp stale_flash(deleted, dropped, linked, hidden) do
    base = "Deleted #{length(deleted)} missing signatures"

    if dropped + linked + hidden == 0 do
      base
    else
      base <> ", map updated: " <> map_delta_text(dropped, linked, hidden)
    end
  end

  defp map_delta_text(dropped, linked, hidden) do
    [{dropped, "dropped"}, {linked, "linked"}, {hidden, "hid"}]
    |> Enum.map_join(", ", fn {count, verb} -> "#{count} #{verb}" end)
  end

  defp preferred_system(systems) do
    known = Enum.reject(systems, & &1.unknown)

    Enum.find(known, &(String.downcase(&1.name || "") == "jita")) || List.first(known)
  end

  defp push_system_patch(socket, name) do
    socket
    |> assign(:system_search, "")
    |> assign(:system_suggestions, [])
    |> push_patch(to: ~p"/#{name}")
  end

  defp select_system_and_patch(socket, system_id) do
    socket = select_system(socket, system_id)

    case socket.assigns[:selected_system_name] do
      nil -> socket
      name -> push_patch(socket, to: ~p"/#{name}")
    end
  end

  defp patch_to_preferred(socket, systems) do
    hidden = hidden_system_ids(socket)
    visible = Enum.reject(systems, &MapSet.member?(hidden, &1.id))

    case preferred_system(visible) do
      %{id: id, name: name} ->
        socket |> select_system(id) |> push_patch(to: ~p"/#{name}")

      nil ->
        push_patch(socket, to: ~p"/dashboard")
    end
  end

  defp autoselect_first_system(%{assigns: %{selected_system_id: nil, systems: systems}} = socket)
       when is_list(systems) and systems != [] do
    case preferred_system(systems) do
      %{id: id, name: name} = system ->
        socket =
          socket
          |> assign(:selected_system_id, id)
          |> assign(:selected_solar_system_id, system.solar_system_id)
          |> assign(:selected_system_name, name)
          |> assign(:chart_system, system)
          |> assign(:signatures, Data.list_signatures(data(socket), id))
          |> assign(:comments, Data.list_comments(data(socket), id))

        schedule_system_detail(socket, system)

      nil ->
        socket
    end
  end

  defp autoselect_first_system(socket), do: socket

  defp subscribe_to_mask(socket, mask_id) do
    Phoenix.PubSub.subscribe(Ztripwire.PubSub, Ztripwire.Tracking.mask_topic(mask_id))
    socket
  end

  defp unsubscribe_from_mask(mask_id) do
    Phoenix.PubSub.unsubscribe(Ztripwire.PubSub, Ztripwire.Tracking.mask_topic(mask_id))
  end

  defp assign_topbar_defaults(socket) do
    socket
    |> assign(:tq_online, false)
    |> assign(:tq_players, nil)
    |> assign(:current_system_name, nil)
    |> assign(:character_online, nil)
    |> assign(:presences, %{})
    |> assign(:topbar_now, DateTime.utc_now())
    |> assign(:grid_locked, true)
    |> assign(:system_search, "")
    |> assign(:system_suggestions, [])
    |> assign(:show_row_guides, true)
    |> assign(:show_row_counts, true)
    |> assign(:show_jump_lines, true)
    |> assign(:show_line_glow, true)
    |> assign(:show_node_badges, true)
    |> assign(:show_favorites, false)
    |> assign(:favorite_leaves, [])
    |> assign(:favorite_reason, nil)
    |> assign(:favorite_cache, nil)
    |> assign(:thera_entries, [])
    |> assign(:known_space_locations, %{})
    |> assign(:character_system_ids, MapSet.new())
    |> assign(:widget_system, true)
    |> assign(:widget_notes, true)
    |> assign(:widget_signatures, true)
    |> assign(:widget_map, true)
    |> assign(:widget_positions, Layouts.default_widgets())
    |> assign(:layouts, [])
    |> assign(:active_layout, nil)
    |> assign(:layout_name, "")
    |> assign(:layout_errors, [])
    |> assign(:line_weight, 2)
    |> assign(:node_spacing, 100)
    |> assign(:node_roundness, "oval")
    |> assign(:map_scale, 100)
    |> assign(:background_image, nil)
    |> assign(:show_background_image, true)
    |> assign(:show_background_video, true)
    |> assign(:sso_configured?, false)
    |> assign(:occupants, [])
    |> assign(:system_info, nil)
    |> assign(:chart_range, "24h")
    |> assign(:chart_view, "graph")
    |> assign(:chart_hidden, MapSet.new())
    |> assign(:chart_data, %{labels: [], jumps: [], ship_kills: [], pod_kills: [], npc_kills: []})
    |> assign(:kill_stream, [])
    |> assign(:map_locked, false)
    |> assign(:collapsed_by_map, %{})
    |> assign(:undo, %{})
    |> assign(:redo, %{})
    |> assign(:map_modal_open, false)
    |> assign(:map_form, %{
      "name" => "",
      "home" => "",
      "include_thera" => false,
      "show_all" => false
    })
    |> assign(:map_errors, [])
  end

  defp toggle_visibility(socket, id, attrs_fn) do
    with {char_id, ""} <- Integer.parse(to_string(id)),
         %{} = character <- Enum.find(socket.assigns.characters, &(&1.id == char_id)),
         {{:ok, updated}, data} <- Data.update_character(data(socket), character.id, attrs_fn) do
      socket = put_data(socket, data)

      characters =
        Enum.map(socket.assigns.characters, fn c ->
          if c.id == updated.id, do: updated, else: c
        end)

      character =
        if socket.assigns.character && socket.assigns.character.id == updated.id,
          do: updated,
          else: socket.assigns.character

      {:noreply,
       socket
       |> assign(:character, character)
       |> assign(:characters, characters)
       |> refresh_occupants()}
    else
      _ -> {:noreply, put_flash(socket, :error, "Character not found")}
    end
  end

  defp automapper_flash(false, count), do: "Auto-mapper off for #{character_count(count)}"
  defp automapper_flash(true, count), do: "Auto-mapper on for #{character_count(count)}"

  defp character_count(1), do: "1 character"
  defp character_count(count), do: "#{count} characters"

  defp tracked_characters(%{assigns: assigns}), do: tracked_characters(assigns[:characters])

  defp tracked_characters(characters) do
    characters
    |> List.wrap()
    |> Enum.filter(&tracked?/1)
  end

  defp automapper_on?(%{automapper: false}), do: false
  defp automapper_on?(_character), do: true

  defp sync_character_tracking(socket, character) do
    cond do
      demo?(socket) ->
        socket

      tracked?(character) ->
        if character.refresh_token do
          Tracking.ensure_poller(character)

          if socket.assigns[:viewer_tracked?] do
            Tracking.add_viewer(character, self(), viewer_target(socket))
          end
        end

        request_topbar_data(socket)

      true ->
        Tracking.remove_viewer(character)
        request_topbar_data(socket)
    end
  end

  defp schedule_topbar_load(socket) do
    if connected?(socket) and topbar_esi_enabled?() do
      send(self(), :load_topbar)
    end

    socket
  end

  defp schedule_thera_load(%{assigns: %{demo?: true}} = socket), do: socket

  defp schedule_thera_load(%{assigns: %{include_thera: true}} = socket) do
    if connected?(socket), do: send(self(), :load_thera)
    socket
  end

  defp schedule_thera_load(socket), do: socket

  defp schedule_topbar_refresh do
    Process.send_after(self(), :refresh_topbar, @topbar_refresh_ms)
  end

  defp request_topbar_data(%{assigns: %{demo?: true}} = socket), do: socket

  defp request_topbar_data(socket) do
    if topbar_esi_enabled?() do
      pid = self()
      character = socket.assigns.character
      characters = socket.assigns.characters
      show_all = socket.assigns[:show_all]
      eve_id = character && character.eve_id

      Task.start(fn ->
        send(pid, {:topbar_loaded, eve_id, fetch_topbar_data(character, characters, show_all)})
      end)
    end

    socket
  end

  defp schedule_chart_refresh(socket \\ nil) do
    if is_nil(socket) || connected?(socket) do
      Process.send_after(self(), :refresh_chart, @chart_refresh_ms)
    end

    socket
  end

  defp topbar_esi_enabled? do
    Application.get_env(:ztripwire, :topbar_esi, true)
  end

  defp fetch_topbar_data(character, characters, show_all) do
    {tq_online, tq_players} =
      case ESI.get_status() do
        {:ok, %{"players" => players}} -> {true, players}
        _ -> {false, nil}
      end

    presences = Tracking.presences(characters)

    presence =
      presences
      |> Map.get(character.eve_id, %{})
      |> then(&Map.merge(empty_presence(), &1))

    known_space_locations =
      if show_all do
        fetch_known_space_locations(characters, presences)
      else
        %{}
      end

    %{
      tq_online: tq_online,
      tq_players: tq_players,
      current_system_name: presence.system_name,
      character_online: presence.online,
      ship_type_id: presence.ship_type_id,
      presences: presences,
      known_space_locations: known_space_locations,
      now: DateTime.utc_now()
    }
  end

  defp fetch_known_space_locations(characters, presences) do
    characters
    |> List.wrap()
    |> Enum.reduce(%{}, fn character, acc ->
      presence = Map.get(presences, character.eve_id, %{})
      solar = presence[:solar_system_id]

      cond do
        is_integer(solar) and Map.get(character, :tracked, true) ->
          Map.put(acc, character.eve_id, %{
            solar_system_id: solar,
            system_name: presence[:system_name]
          })

        true ->
          case fetch_known_space_location(character) do
            {:ok, solar, name} ->
              Map.put(acc, character.eve_id, %{solar_system_id: solar, system_name: name})

            _ when is_integer(solar) ->
              Map.put(acc, character.eve_id, %{
                solar_system_id: solar,
                system_name: presence[:system_name]
              })

            _ ->
              acc
          end
      end
    end)
  end

  defp fetch_known_space_location(%{refresh_token: nil}), do: :error

  defp fetch_known_space_location(character) do
    with {:ok, token} <- ESI.valid_access_token(character),
         {:ok, %{"solar_system_id" => solar}} when is_integer(solar) <-
           ESI.get_character_location(character.eve_id, token, character, source: :known_space) do
      {:ok, solar, Systems.name_for(solar)}
    else
      _ -> :error
    end
  end

  defp empty_presence,
    do: %{system_name: nil, online: nil, ship_name: nil, ship_type_id: nil, ship_type_name: nil}

  defp schedule_system_detail(socket, system) do
    if connected?(socket) do
      pid = self()
      solar_system_id = system.solar_system_id
      range = socket.assigns[:chart_range] || "24h"
      view = chart_view(socket)

      if demo?(socket) do
        state = data(socket)

        Task.start(fn ->
          send(pid, {:system_info_loaded, solar_system_id, Demo.system_info(system)})

          if view == "graph" do
            send(
              pid,
              {:chart_data_loaded, solar_system_id, range, Demo.chart_data(state, system, range)}
            )
          end

          if view == "feed" do
            send(pid, {:kill_stream_loaded, solar_system_id, Demo.kill_stream(system)})
          end
        end)
      else
        Task.start(fn ->
          send(
            pid,
            {:system_info_loaded, solar_system_id,
             Ztripwire.Systems.fetch_info(system, sde_info: Ztripwire.Systems.sde_info(system))}
          )
        end)

        if view == "graph" do
          Task.start(fn ->
            send(pid, {:chart_data_loaded, solar_system_id, range, chart_data_for(system, range)})
          end)
        end

        if view == "feed" do
          Task.start(fn ->
            send(
              pid,
              {:kill_stream_loaded, solar_system_id,
               Ztripwire.ZKill.recent_kills(solar_system_id)}
            )
          end)
        end
      end
    end

    socket
  end

  defp schedule_chart_reload(socket) do
    if connected?(socket) and socket.assigns[:chart_system] do
      system = socket.assigns.chart_system
      solar_system_id = system.solar_system_id
      range = socket.assigns[:chart_range] || "24h"

      if demo?(socket) do
        send(
          self(),
          {:chart_data_loaded, solar_system_id, range,
           Demo.chart_data(data(socket), system, range)}
        )
      else
        Task.start(fn ->
          send(
            self(),
            {:chart_data_loaded, solar_system_id, range, chart_data_for(system, range)}
          )
        end)
      end
    end

    socket
  end

  defp schedule_kill_reload(socket) do
    if connected?(socket) and socket.assigns[:chart_system] do
      system = socket.assigns.chart_system
      solar_system_id = system.solar_system_id

      if demo?(socket) do
        send(self(), {:kill_stream_loaded, solar_system_id, Demo.kill_stream(system)})
      else
        Task.start(fn ->
          send(
            self(),
            {:kill_stream_loaded, solar_system_id, Ztripwire.ZKill.recent_kills(solar_system_id)}
          )
        end)
      end
    end

    socket
  end

  defp reload_chart_view(socket, "feed"), do: schedule_kill_reload(socket)
  defp reload_chart_view(socket, _view), do: schedule_chart_reload(socket)

  defp reset_chart_data(socket, "graph") do
    assign(socket, :chart_data, empty_chart_data(socket.assigns[:chart_range] || "24h"))
  end

  defp reset_chart_data(socket, _view), do: socket

  defp chart_view(socket), do: socket.assigns[:chart_view] || "graph"

  defp info_to_assign({:ok, info}), do: info
  defp info_to_assign({:error, :wormhole}), do: %{wormhole: true}
  defp info_to_assign(_), do: nil

  defp empty_chart_data(range) do
    labels = range_labels(range)
    zeros = List.duplicate(0, length(labels))
    %{labels: labels, jumps: zeros, ship_kills: zeros, pod_kills: zeros, npc_kills: zeros}
  end

  defp chart_data_for(system, range) do
    labels = range_labels(range)
    width = bucket_width_hours(range)
    now = DateTime.utc_now()
    since = DateTime.add(now, -length(labels) * width * 3600, :second)

    case chart_activity(system, since, now, length(labels), width) do
      {jumps, ship_kills, pod_kills, npc_kills} ->
        %{
          labels: labels,
          jumps: jumps,
          ship_kills: ship_kills,
          pod_kills: pod_kills,
          npc_kills: npc_kills
        }

      nil ->
        chart_fallback(system, labels, width, now, since)
    end
  end

  defp chart_activity(system, since, now, count, width) do
    if Ztripwire.Systems.esi_resolvable?(system) do
      case Ztripwire.Mapping.list_system_activity(system.solar_system_id, since) do
        [] -> nil
        rows -> Ztripwire.Mapping.bucket_activity(rows, now, count, width)
      end
    end
  end

  defp chart_fallback(system, labels, width, now, since) do
    {ship_kills, pod_kills} =
      case Ztripwire.ZKill.kill_history(system.solar_system_id, since: since) do
        {:ok, kills} -> Ztripwire.ZKill.bucket(kills, now, length(labels), width)
        {:error, _} -> {List.duplicate(0, length(labels)), List.duplicate(0, length(labels))}
      end

    {jumps, npc_kills} =
      if Ztripwire.Systems.esi_resolvable?(system) do
        activity = Ztripwire.ESI.system_activity(system.solar_system_id)
        tip = fn value -> List.duplicate(0, length(labels) - 1) ++ [value] end
        {tip.(activity.jumps), tip.(activity.npc_kills)}
      else
        {List.duplicate(0, length(labels)), List.duplicate(0, length(labels))}
      end

    %{
      labels: labels,
      jumps: jumps,
      ship_kills: ship_kills,
      pod_kills: pod_kills,
      npc_kills: npc_kills
    }
  end

  defp bucket_width_hours("48h"), do: 6
  defp bucket_width_hours("week"), do: 24
  defp bucket_width_hours(_), do: 3

  defp range_labels("48h"), do: ["48h", "42h", "36h", "30h", "24h", "18h", "12h", "6h", "0h"]
  defp range_labels("week"), do: ["7d", "6d", "5d", "4d", "3d", "2d", "1d", "0d"]
  defp range_labels(_), do: ["24h", "21h", "18h", "15h", "12h", "9h", "6h", "3h", "0h"]

  defp chart_payload(data, hidden, series) do
    data = data || %{labels: [], jumps: [], ship_kills: [], pod_kills: [], npc_kills: []}

    %{
      "labels" => data.labels,
      "jumps" => data.jumps,
      "ship_kills" => data.ship_kills,
      "pod_kills" => data.pod_kills,
      "npc_kills" => data.npc_kills,
      "hidden" => MapSet.to_list(hidden),
      "series" => series
    }
  end

  defp chart_series(nil), do: []

  defp chart_series(system) do
    if Ztripwire.Systems.esi_resolvable?(system),
      do: ["jumps", "ship_kills", "pod_kills", "npc_kills"],
      else: ["ship_kills", "pod_kills"]
  end

  defp flash_changeset_errors(socket, changeset) do
    put_flash(socket, :error, changeset_message(changeset))
  end
end
