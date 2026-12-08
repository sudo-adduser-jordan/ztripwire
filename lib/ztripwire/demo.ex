defmodule Ztripwire.Demo do
  alias Ztripwire.Accounts.Character
  alias Ztripwire.Demo.{Fixture, State}
  alias Ztripwire.Layouts
  alias Ztripwire.Layouts.Layout
  alias Ztripwire.Mapping
  alias Ztripwire.Mapping.{Comment, MapConnection, MapSystem, Signature}
  alias Ztripwire.Mapping.Links
  alias Ztripwire.Mapping.WormholeSignatures
  alias Ztripwire.Mapping.Map, as: ChainMap
  alias Ztripwire.Masks.{Mask, MaskCorporation}
  alias Ztripwire.Settings
  alias Ztripwire.Signatures, as: SigParser

  @character_eve_id 9_000_002
  @character_name "Demo User"
  @mate_corporation_id 98_500_001
  @mate_alliance_id 99_000_001

  @mates [
    %{
      name: "Vexa Dural",
      eve_id: 9_500_001,
      system_alias: "Home",
      ship_name: "Hollow Point",
      ship_type_name: "Loki",
      ship_type_id: 29_990
    },
    %{
      name: "Korrin Vale",
      eve_id: 9_500_002,
      system_alias: "Home",
      ship_name: "Pale Horizon",
      ship_type_name: "Tengu",
      ship_type_id: 29_984
    },
    %{
      name: "Nyx Ardent",
      eve_id: 9_500_003,
      system_alias: "Home",
      ship_name: "Quiet Hand",
      ship_type_name: "Astero",
      ship_type_id: 33_468
    },
    %{
      name: "Sable Fenn",
      eve_id: 9_500_004,
      system_name: "Jita",
      ship_name: "Long Odds",
      ship_type_name: "Stratios",
      ship_type_id: 33_470
    },
    %{
      name: "Orm Kestrel",
      eve_id: 9_500_005,
      system_name: "Jita",
      ship_name: "No Wake",
      ship_type_name: "Buzzard",
      ship_type_id: 11_196
    },
    %{
      name: "Rhea Talvan",
      eve_id: 9_500_006,
      system_name: "Amarr",
      ship_name: "Cold Iron",
      ship_type_name: "Legion",
      ship_type_id: 29_986
    },
    %{
      name: "Jax Corvane",
      eve_id: 9_500_007,
      system_name: "Dodixie",
      ship_name: "Dust Chaser",
      ship_type_name: "Proteus",
      ship_type_id: 29_988
    },
    %{
      name: "Ilya Stroud",
      eve_id: 9_500_008,
      system_name: "Rens",
      ship_name: "Short Fuse",
      ship_type_name: "Manticore",
      ship_type_id: 12_032
    },
    %{
      name: "Pell Mercer",
      eve_id: 9_500_009,
      system_name: "J150323",
      ship_name: "Hard Lesson",
      ship_type_name: "Sabre",
      ship_type_id: 22_456
    },
    %{
      name: "Wren Sato",
      eve_id: 9_500_010,
      system_name: "J150334",
      ship_name: "Good Company",
      ship_type_name: "Porpoise",
      ship_type_id: 42_244
    }
  ]

  def character_eve_id, do: @character_eve_id

  def character_name, do: @character_name

  def mates, do: @mates

  def fixture, do: Fixture.build()

  def characters(%State{} = state) do
    case state.characters do
      [] -> List.wrap(state.character)
      characters -> characters
    end
  end

  def presences(%State{} = state) do
    Map.new(characters(state), fn character ->
      location = Map.get(state.locations, character.eve_id, %{})

      {character.eve_id,
       %{
         system_name: location[:system_name],
         online: Map.get(location, :online, true),
         ship_name: location[:ship_name],
         ship_type_id: location[:ship_type_id],
         ship_type_name: location[:ship_type_name]
       }}
    end)
  end

  def topbar_players, do: 24_317

  def reset_map(%State{} = state, mask_id) do
    case get_mask(state, mask_id) do
      nil ->
        {state, nil}

      mask ->
        state = delete_chain(state, mask_id)
        Fixture.build_chain(state, mask)
    end
  end

  def default_mask(%State{masks: masks}) do
    Enum.find(masks, &(&1.kind == "corporation")) ||
      Enum.find(masks, &(&1.kind == "personal")) || List.first(masks)
  end

  def get_mask(%State{} = state, id),
    do: Enum.find(state.masks, &(to_string(&1.id) == to_string(id)))

  def list_masks(%State{} = state) do
    state.masks
    |> Enum.reject(&(&1.kind == "demo"))
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def list_masks_for_character(%State{} = state), do: list_masks_for_characters(state)

  def list_masks_for_characters(%State{} = state, characters_list \\ nil) do
    characters = characters_list || characters(state)
    corporation_ids = characters |> Enum.map(& &1.corporation_id) |> MapSet.new()
    alliance_ids = characters |> Enum.map(& &1.alliance_id) |> MapSet.new()
    character_ids = characters |> Enum.map(& &1.id) |> MapSet.new()

    corporation_mask_ids =
      state.mask_corporations
      |> Enum.filter(fn {_mask_id, rows} ->
        Enum.any?(rows, &MapSet.member?(corporation_ids, &1.corporation_id))
      end)
      |> Enum.map(&elem(&1, 0))

    state.masks
    |> Enum.reject(&(&1.kind == "demo"))
    |> Enum.filter(fn mask ->
      cond do
        mask.kind in ["personal", "public"] ->
          true

        mask.kind == "corporation" ->
          is_integer(mask.eve_owner_id) and
            (MapSet.member?(corporation_ids, mask.eve_owner_id) or
               mask.id in corporation_mask_ids)

        mask.kind == "alliance" ->
          is_integer(mask.eve_owner_id) and MapSet.member?(alliance_ids, mask.eve_owner_id)

        true ->
          members(state, mask.id) |> Enum.any?(&MapSet.member?(character_ids, &1.id))
      end
    end)
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def list_admin_masks(%State{} = state) do
    state.masks
    |> Enum.reject(&(&1.kind in ["personal", "demo"]))
    |> Enum.sort_by(&{kind_rank(&1.kind), &1.name})
  end

  def members(%State{} = state, mask_id), do: Map.get(state.members, mask_id, [])

  def member?(%State{} = state, mask_id, character_id) do
    Enum.any?(members(state, mask_id), &(&1.id == character_id))
  end

  def create_mask(%State{} = state, attrs) do
    case Ecto.Changeset.apply_action(Mask.changeset(%Mask{}, attrs), :insert) do
      {:ok, mask} ->
        {id, state} = State.take_id(state)
        now = now()
        mask = %{mask | id: id, inserted_at: now, updated_at: now}

        members =
          if state.character do
            Map.put(state.members, mask.id, [state.character])
          else
            state.members
          end

        {{:ok, mask}, %{state | masks: state.masks ++ [mask], members: members}}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_mask_full(%State{} = state, %Mask{} = mask) do
    state = delete_chain(state, mask.id)

    {{:ok, mask},
     %{
       state
       | masks: Enum.reject(state.masks, &(&1.id == mask.id)),
         members: Map.delete(state.members, mask.id),
         mask_corporations: Map.delete(state.mask_corporations, mask.id)
     }}
  end

  def add_mask_corporation(%State{} = state, %Mask{} = mask, corporation_id, name)
      when is_integer(corporation_id) do
    case Enum.find(state.masks, &(&1.id == mask.id)) do
      nil ->
        {{:error, :not_found}, state}

      mask ->
        if state
           |> list_mask_corporations(mask.id)
           |> Enum.any?(&(&1.corporation_id == corporation_id)) do
          {{:ok, mask}, state}
        else
          {id, state} = State.take_id(state)
          now = now()

          row = %MaskCorporation{
            id: id,
            mask_id: mask.id,
            corporation_id: corporation_id,
            name: name,
            inserted_at: now,
            updated_at: now
          }

          rows = list_mask_corporations(state, mask.id) ++ [row]
          state = put_mask_corporations(state, mask.id, rows)
          mask = scope_mask_to_corporation(mask, corporation_id)
          {{:ok, mask}, replace_mask(state, mask)}
        end
    end
  end

  def remove_mask_corporation(%State{} = state, %Mask{} = mask, corporation_id) do
    case Enum.find(state.masks, &(&1.id == mask.id)) do
      nil ->
        {{:error, :not_found}, state}

      mask ->
        rows =
          state
          |> list_mask_corporations(mask.id)
          |> Enum.reject(&(&1.corporation_id == corporation_id))

        state = put_mask_corporations(state, mask.id, rows)

        mask =
          if mask.eve_owner_id in [nil, corporation_id] do
            case rows do
              [%MaskCorporation{corporation_id: primary} | _] ->
                %{mask | kind: "corporation", eve_owner_id: primary, owner_type: "corporation"}

              [] ->
                %{mask | kind: "custom", eve_owner_id: nil, owner_type: nil}
            end
          else
            mask
          end

        {{:ok, mask}, replace_mask(state, mask)}
    end
  end

  def mask_corporation_ids(%State{} = state, %Mask{kind: "corporation"} = mask) do
    rows = list_mask_corporations(state, mask.id)
    Enum.uniq(List.wrap(mask.eve_owner_id) ++ Enum.map(rows, & &1.corporation_id))
  end

  def mask_corporation_ids(_state, _mask), do: []

  def mask_corporations_for_masks(%State{} = state, mask_ids) when is_list(mask_ids) do
    Map.new(mask_ids, &{&1, list_mask_corporations(state, &1)})
  end

  def corporations(%State{} = state) do
    from_rows =
      state.mask_corporations
      |> Enum.flat_map(fn {_mask_id, rows} -> rows end)
      |> Enum.map(&%{id: &1.corporation_id, name: &1.name})

    from_characters =
      state
      |> characters()
      |> Enum.flat_map(fn
        %Character{corporation_id: id, corporation_name: name} when is_integer(id) ->
          [%{id: id, name: name || "Corporation #{id}"}]

        _ ->
          []
      end)

    (from_rows ++ from_characters)
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(& &1.name)
  end

  def list_maps_for_mask(%State{} = state, mask_id) do
    Enum.filter(state.maps, &(&1.mask_id == mask_id))
  end

  def get_map(%State{} = state, id), do: Enum.find(state.maps, &(&1.id == id))

  def get_map!(%State{} = state, id) do
    get_map(state, id) || raise ArgumentError, "map not found"
  end

  def list_systems(%State{} = state, mask_id) do
    state.systems
    |> Enum.filter(&(&1.mask_id == mask_id))
    |> Enum.sort_by(& &1.id)
  end

  def list_visible_systems(%State{} = state, mask_id) do
    state.systems
    |> Enum.filter(&(&1.mask_id == mask_id and is_nil(&1.hidden_at)))
    |> Enum.sort_by(& &1.id)
  end

  def list_chain_systems(%State{} = state, %ChainMap{} = view, show_all) do
    systems =
      case show_all do
        true ->
          list_systems(state, view.mask_id)

        _ ->
          visible = list_visible_systems(state, view.mask_id)

          case home_system_id(state, view) do
            nil ->
              visible

            home_id ->
              reachable = reachable_ids(state, view.mask_id, home_id)
              Enum.filter(visible, &(MapSet.member?(reachable, &1.id) or &1.detached))
          end
      end

    layout_systems(state, view, systems)
  end

  defp layout_systems(%State{} = state, %ChainMap{} = view, systems) do
    ids = MapSet.new(systems, & &1.id)
    by_id = Map.new(state.systems, &{&1.id, &1})

    connections =
      state.connections
      |> Enum.filter(&(&1.mask_id == view.mask_id))
      |> Enum.filter(fn conn ->
        MapSet.member?(ids, conn.from_system_id) and MapSet.member?(ids, conn.to_system_id)
      end)
      |> Enum.map(fn conn ->
        {conn, Map.get(by_id, conn.from_system_id), Map.get(by_id, conn.to_system_id)}
      end)
      |> Mapping.drawn_connections()

    positions =
      Mapping.tree_layout(
        systems,
        connections,
        layout_orientation(state.settings),
        layout_spacing(state.settings),
        root_id: home_system_id(state, view)
      )

    stored = stored_positions(state, view, ids)

    Enum.map(systems, fn system ->
      case Map.get(stored, system.id) || Map.get(positions, system.id) do
        %{x: x, y: y} -> %{system | x: x, y: y}
        _ -> system
      end
    end)
  end

  defp stored_positions(%State{} = state, %ChainMap{} = view, ids) do
    positions = Map.get(state.view_positions, view.id, %{})

    if MapSet.subset?(ids, MapSet.new(Map.keys(positions))), do: positions, else: %{}
  end

  def get_system(%State{} = state, id), do: Enum.find(state.systems, &(&1.id == id))

  def get_system!(%State{} = state, id) do
    get_system(state, id) || raise ArgumentError, "system not found"
  end

  def get_system_by_solar(%State{} = state, mask_id, solar) do
    Enum.find(state.systems, &(&1.mask_id == mask_id and &1.solar_system_id == solar))
  end

  def list_connections(%State{} = state, mask_id) do
    state.connections
    |> Enum.filter(&(&1.mask_id == mask_id))
    |> Enum.sort_by(& &1.id)
  end

  def list_connections_with_endpoints(%State{} = state, mask_id) do
    by_id = Map.new(state.systems, &{&1.id, &1})

    state
    |> list_connections(mask_id)
    |> Enum.map(fn conn ->
      {conn, Map.get(by_id, conn.from_system_id), Map.get(by_id, conn.to_system_id)}
    end)
  end

  def connection_between(%State{} = state, mask_id, from_id, to_id) do
    Enum.find(state.connections, fn conn ->
      conn.mask_id == mask_id and
        ((conn.from_system_id == from_id and conn.to_system_id == to_id) or
           (conn.from_system_id == to_id and conn.to_system_id == from_id))
    end)
  end

  def list_signatures(%State{} = state, system_id) do
    state.signatures
    |> Enum.filter(&(&1.map_system_id == system_id))
    |> Enum.sort_by(& &1.sig_id)
  end

  def list_wormhole_signatures(%State{} = state, mask_id) do
    ids =
      state.systems |> Enum.filter(&(&1.mask_id == mask_id)) |> Enum.map(& &1.id) |> MapSet.new()

    state.signatures
    |> Enum.filter(&(&1.site_type == "wormhole" and MapSet.member?(ids, &1.map_system_id)))
    |> Enum.sort_by(& &1.sig_id)
  end

  def signature_system_ids(%State{} = state, mask_id) do
    ids =
      state.systems |> Enum.filter(&(&1.mask_id == mask_id)) |> Enum.map(& &1.id) |> MapSet.new()

    state.signatures
    |> Enum.filter(&MapSet.member?(ids, &1.map_system_id))
    |> Enum.map(& &1.map_system_id)
    |> Enum.uniq()
  end

  def content_system_ids(%State{} = state, mask_id) do
    systems = Enum.filter(state.systems, &(&1.mask_id == mask_id))
    ids = MapSet.new(systems, & &1.id)

    signature_ids =
      state.signatures
      |> Enum.filter(&MapSet.member?(ids, &1.map_system_id))
      |> Enum.map(& &1.map_system_id)

    comment_ids =
      state.comments
      |> Enum.filter(&MapSet.member?(ids, &1.map_system_id))
      |> Enum.map(& &1.map_system_id)

    favorite_ids =
      systems
      |> Enum.filter(& &1.favorite)
      |> Enum.map(& &1.id)

    Enum.uniq(signature_ids ++ comment_ids ++ favorite_ids)
  end

  def get_signature(%State{} = state, id) do
    Enum.find(state.signatures, &(to_string(&1.id) == to_string(id)))
  end

  def get_signature!(%State{} = state, id) do
    get_signature(state, id) || raise ArgumentError, "signature not found"
  end

  def list_comments(%State{} = state, system_id) do
    state.comments
    |> Enum.filter(&(&1.map_system_id == system_id))
    |> Enum.sort_by(&{!Map.get(&1, :sticky, false), &1.id})
  end

  def get_comment(%State{} = state, id), do: Enum.find(state.comments, &(&1.id == id))

  def get_comment!(%State{} = state, id) do
    get_comment(state, id) || raise ArgumentError, "comment not found"
  end

  def list_system_stats(%State{} = state, mask_id) do
    ids =
      state.systems |> Enum.filter(&(&1.mask_id == mask_id)) |> Enum.map(& &1.id) |> MapSet.new()

    state.stats
    |> Enum.filter(&MapSet.member?(ids, &1.map_system_id))
    |> Map.new(&{&1.map_system_id, &1})
  end

  @stat_fields [
    :signatures_added,
    :signatures_updated,
    :signatures_deleted,
    :wormholes_added,
    :wormholes_updated,
    :wormholes_deleted,
    :comments_added,
    :comments_updated,
    :comments_deleted,
    :systems_visited
  ]

  def account_statistics(%State{} = state) do
    characters = characters(state)

    totals =
      Enum.reduce(@stat_fields, %{}, fn field, acc ->
        Map.put(acc, field, Enum.reduce(characters, 0, &((Map.get(&1, field) || 0) + &2)))
      end)

    last_login =
      characters
      |> Enum.map(& &1.last_login_at)
      |> Enum.reject(&is_nil/1)
      |> Enum.max(fn -> nil end)

    Map.merge(totals, %{
      logins: Enum.reduce(characters, 0, &((&1.login_count || 0) + &2)),
      last_login: last_login
    })
  end

  def occupants(%State{} = state, mask_id) do
    if state.tracking? do
      character_occupants(state, mask_id) ++
        Enum.flat_map(@mates, &mate_occupant(state, mask_id, &1))
    else
      []
    end
  end

  defp character_occupants(%State{} = state, mask_id) do
    state
    |> characters()
    |> Enum.filter(&(&1.tracked != false and &1.character_on_chain))
    |> Enum.flat_map(fn character ->
      location = Map.get(state.locations, character.eve_id, %{})

      case get_system_by_solar(state, mask_id, location[:solar_system_id]) do
        %MapSystem{} = system ->
          ship? = character.ship_on_chain

          [
            presence(
              character.name,
              character.eve_id,
              character.corporation_id,
              character.alliance_id,
              system,
              if(ship?, do: location[:ship_name]),
              if(ship?, do: location[:ship_type_name]),
              if(ship?, do: location[:ship_type_id])
            )
          ]

        _ ->
          []
      end
    end)
  end

  defp mate_occupant(state, mask_id, mate) do
    case mate_system(state, mask_id, mate) do
      %MapSystem{} = system ->
        [
          presence(
            mate.name,
            mate.eve_id,
            @mate_corporation_id,
            @mate_alliance_id,
            system,
            mate.ship_name,
            mate.ship_type_name,
            mate.ship_type_id
          )
        ]

      nil ->
        []
    end
  end

  defp mate_system(state, mask_id, %{system_alias: alias_name}),
    do: system_by_alias(state, mask_id, alias_name)

  defp mate_system(state, mask_id, %{system_name: name}),
    do: system_by_name(state, mask_id, name)

  defp presence(
         name,
         eve_id,
         corporation_id,
         alliance_id,
         system,
         ship_name,
         ship_type_name,
         ship_type_id
       ) do
    %{
      character_name: name,
      eve_id: eve_id,
      corporation_id: corporation_id,
      alliance_id: alliance_id,
      solar_system_id: system.solar_system_id,
      system_id: system.id,
      system_name: system.name,
      ship_name: ship_name,
      ship_type_name: ship_type_name,
      ship_type_id: ship_type_id
    }
  end

  defp system_by_alias(%State{} = state, mask_id, alias_name) do
    Enum.find(state.systems, &(&1.mask_id == mask_id and &1.alias == alias_name))
  end

  defp system_by_name(%State{} = state, mask_id, name) do
    Enum.find(state.systems, &(&1.mask_id == mask_id and &1.name == name))
  end

  def set_tracking(%State{} = state, tracking?),
    do: {{:ok, state}, %{state | tracking?: tracking?}}

  def branding(%State{branding: branding}), do: branding

  def set_branding(%State{} = state, nil), do: %{state | branding: nil}

  def set_branding(%State{} = state, %{id: id, name: name}) do
    %{
      state
      | branding: %{
          corporation_id: id,
          name: name,
          image_url: "/images/alliance-default.png"
        }
    }
  end

  def system_info(system), do: Ztripwire.Demo.Chart.info(system)

  def chart_data(%State{} = state, system, range),
    do: Ztripwire.Demo.Chart.data(state, system, range)

  def kill_stream(system), do: Ztripwire.Demo.Chart.kills(system)

  def settings_assigns(%State{settings: settings}), do: Settings.assigns(settings)

  def put_setting(%State{} = state, key, value),
    do: put_settings(state, %{key => value})

  def put_settings(%State{} = state, attrs) do
    case Settings.change(state.settings, attrs) do
      {:ok, settings} -> {{:ok, settings}, %{state | settings: settings}}
      {:error, changeset} -> {{:error, changeset}, state}
    end
  end

  def list_layouts(%State{} = state) do
    Layouts.core_layouts() ++ Enum.map(state.layouts, &Layouts.normalize_layout/1)
  end

  def get_layout(%State{}, nil), do: nil

  def get_layout(%State{}, "core:" <> _ = id) do
    Enum.find(Layouts.core_layouts(), &(&1.id == id))
  end

  def get_layout(%State{} = state, "saved:" <> _ = raw) do
    with {:ok, id} <- Layouts.parse_saved_layout_id(raw),
         %Layout{} = layout <- Enum.find(state.layouts, &(&1.id == id)) do
      Layouts.normalize_layout(layout)
    else
      _ -> nil
    end
  end

  def get_layout(%State{}, _id), do: nil

  def arrangement(%State{settings: settings}) do
    case settings.widget_layout do
      %{} = widgets -> Layouts.normalize_widgets(widgets)
      _ -> Layouts.default_widgets()
    end
  end

  def resolve_active(%State{settings: settings} = state),
    do: get_layout(state, settings.active_layout)

  def put_arrangement(%State{} = state, widgets, active_id \\ nil) do
    merged =
      state
      |> arrangement()
      |> Layouts.merge_widget_maps(widgets)
      |> Layouts.normalize_widgets()

    attrs =
      Map.merge(
        %{widget_layout: merged, active_layout: active_id},
        Layouts.visibility_attrs(merged)
      )

    case Settings.change(state.settings, attrs) do
      {:ok, settings} -> {{:ok, settings}, %{state | settings: settings}}
      {:error, changeset} -> {{:error, changeset}, state}
    end
  end

  def reset_arrangement(%State{} = state) do
    attrs =
      Map.merge(
        %{widget_layout: nil, active_layout: nil},
        Layouts.visibility_attrs(Layouts.default_widgets())
      )

    case Settings.change(state.settings, attrs) do
      {:ok, settings} -> {{:ok, settings}, %{state | settings: settings}}
      {:error, changeset} -> {{:error, changeset}, state}
    end
  end

  def save_layout(%State{} = state, name, widgets) do
    changeset = Layout.changeset(%Layout{}, %{name: name, widgets: widgets})

    case Ecto.Changeset.apply_action(changeset, :insert) do
      {:ok, layout} ->
        {id, state} = State.take_id(state)
        now = now()

        layout = %{
          layout
          | id: id,
            widgets: Layouts.normalize_widgets(layout.widgets),
            inserted_at: now,
            updated_at: now
        }

        {{:ok, layout}, %{state | layouts: state.layouts ++ [layout]}}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_layout(%State{} = state, "core:" <> _), do: {{:error, :core}, state}

  def delete_layout(%State{} = state, "saved:" <> _ = raw) do
    with {:ok, id} <- Layouts.parse_saved_layout_id(raw),
         %Layout{} = layout <- Enum.find(state.layouts, &(&1.id == id)) do
      {{:ok, layout}, %{state | layouts: Enum.reject(state.layouts, &(&1.id == id))}}
    else
      _ -> {{:error, :not_found}, state}
    end
  end

  def delete_layout(%State{} = state, _id), do: {{:error, :not_found}, state}

  def update_character(%State{} = state, id, attrs_fn) do
    case find_account_character(state, id) do
      nil ->
        {{:error, :not_found}, state}

      character ->
        case Ecto.Changeset.change(character, attrs_fn.(character))
             |> Ecto.Changeset.apply_action(:update) do
          {:ok, updated} ->
            state = replace_character(state, updated)
            {{:ok, updated}, state}

          {:error, changeset} ->
            {{:error, changeset}, state}
        end
    end
  end

  def add_character(%State{character_pool: [character | rest]} = state) do
    state = %{
      state
      | character: character,
        characters: state.characters ++ [character],
        character_pool: rest
    }

    state = add_character_to_masks(state, character)
    {_result, state} = update_character(state, character.id, fn _ -> %{tracked: true} end)
    {{:ok, character}, state}
  end

  def add_character(%State{} = state), do: {{:error, :empty}, state}

  def remove_character(%State{} = state, id) do
    case Enum.find(state.characters, &(&1.id == id)) do
      nil ->
        {{:error, :not_found}, state}

      character ->
        characters = Enum.reject(state.characters, &(&1.id == id))

        members =
          Map.new(state.members, fn {mask_id, list} ->
            {mask_id, Enum.reject(list, &(&1.id == id))}
          end)

        state = %{
          state
          | characters: characters,
            members: members,
            locations: Map.delete(state.locations, character.eve_id)
        }

        state =
          if state.character && state.character.id == id do
            %{state | character: List.first(characters)}
          else
            state
          end

        {{:ok, character}, state}
    end
  end

  def add_member(%State{} = state, mask_id, eve_id, name)
      when is_integer(eve_id) and is_binary(name) do
    case get_mask(state, mask_id) do
      nil ->
        {{:error, :forbidden}, state}

      _mask ->
        case find_character(state, eve_id) do
          nil ->
            character = %Character{
              id: eve_id,
              eve_id: eve_id,
              name: name,
              is_admin: false,
              ship_on_chain: true,
              character_on_chain: true,
              automapper: false,
              tracked: false,
              inserted_at: now(),
              updated_at: now()
            }

            members =
              Map.update(state.members, mask_id, [character], &(&1 ++ [character]))

            {{:ok, character}, %{state | members: members}}

          character ->
            members =
              Map.update(state.members, mask_id, [character], fn current ->
                if Enum.any?(current, &(&1.id == character.id)),
                  do: current,
                  else: current ++ [character]
              end)

            {{:ok, character}, %{state | members: members}}
        end
    end
  end

  def add_member(%State{} = state, _mask_id, _eve_id, _name), do: {{:error, :forbidden}, state}

  def remove_member(%State{} = state, mask_id, member_id) do
    members = Map.get(state.members, mask_id, [])

    case Enum.find(members, &(&1.id == member_id)) do
      nil ->
        {{:error, :not_found}, state}

      member ->
        updated = Enum.reject(members, &(&1.id == member_id))
        {{:ok, member}, %{state | members: Map.put(state.members, mask_id, updated)}}
    end
  end

  def create_map(%State{} = state, attrs) do
    case Ecto.Changeset.apply_action(ChainMap.changeset(%ChainMap{}, attrs), :insert) do
      {:ok, map} ->
        {map, state} = add_map(state, map)
        {{:ok, map}, state}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  defp add_map(%State{} = state, %ChainMap{} = map) do
    {id, state} = State.take_id(state)
    now = now()
    map = %{map | id: id, inserted_at: now, updated_at: now}
    {map, %{state | maps: state.maps ++ [map]}}
  end

  def update_map(%State{} = state, %ChainMap{} = map, attrs) do
    case Ecto.Changeset.apply_action(ChainMap.changeset(map, attrs), :update) do
      {:ok, updated} ->
        updated = %{updated | updated_at: now()}

        {{:ok, updated},
         %{state | maps: Enum.map(state.maps, &if(&1.id == map.id, do: updated, else: &1))}}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_map_full(%State{} = state, %ChainMap{} = map) do
    last? = state.maps |> Enum.filter(&(&1.mask_id == map.mask_id)) |> length() <= 1

    state =
      if last? do
        system_ids =
          state.systems
          |> Enum.filter(&(&1.mask_id == map.mask_id))
          |> Enum.map(& &1.id)
          |> MapSet.new()

        %{
          state
          | systems: Enum.reject(state.systems, &MapSet.member?(system_ids, &1.id)),
            connections: Enum.reject(state.connections, &(&1.mask_id == map.mask_id)),
            signatures:
              Enum.reject(state.signatures, &MapSet.member?(system_ids, &1.map_system_id)),
            comments: Enum.reject(state.comments, &MapSet.member?(system_ids, &1.map_system_id)),
            stats: Enum.reject(state.stats, &MapSet.member?(system_ids, &1.map_system_id))
        }
      else
        state
      end

    state = %{state | maps: Enum.reject(state.maps, &(&1.id == map.id))}
    {{:ok, map}, state}
  end

  def add_system_to_map(%State{} = state, %ChainMap{} = map, attrs, opts \\ []) do
    attrs =
      if Keyword.get(opts, :fill?, true) do
        put_system_data(attrs)
      else
        attrs
      end

    solar = solar_system_id(attrs)
    unknown? = attrs[:unknown] || attrs["unknown"] || false

    existing =
      if is_integer(solar) and solar > 0 and not unknown? do
        get_system_by_solar(state, map.mask_id, solar)
      end

    case existing do
      %MapSystem{} = system ->
        {_, state} = unhide_systems(state, [system.id])
        system = %{system | hidden_at: nil}
        {state, _system} = ensure_view_position(state, map, system)
        {{:ok, system}, state}

      nil ->
        case Ecto.Changeset.apply_action(
               MapSystem.changeset(%MapSystem{mask_id: map.mask_id}, attrs),
               :insert
             ) do
          {:ok, system} ->
            {id, state} = State.take_id(state)
            now = now()
            system = %{system | id: id, inserted_at: now, updated_at: now}
            {state, system} = ensure_jita_notes(state, system)
            {state, system} = ensure_view_position(state, map, system)
            {{:ok, system}, %{state | systems: state.systems ++ [system]}}

          {:error, changeset} ->
            {{:error, changeset}, state}
        end
    end
  end

  defp ensure_view_position(%State{} = state, _view, system), do: {state, system}

  def ensure_chain_system(%State{} = state, %ChainMap{} = map, attrs) do
    solar = attrs[:solar_system_id] || attrs["solar_system_id"]

    case get_system_by_solar(state, map.mask_id, solar) do
      %MapSystem{} = system ->
        {_, state} = unhide_systems(state, [system.id])
        system = %{system | hidden_at: nil}
        {state, system} = ensure_view_position(state, map, system)
        {{:ok, system, false}, state}

      nil ->
        attrs = Map.merge(%{x: 460.0, y: 300.0}, attrs)

        case add_system_to_map(state, map, attrs) do
          {{:ok, system}, state} -> {{:ok, system, true}, state}
          error -> error
        end
    end
  end

  def update_system(%State{} = state, %MapSystem{unknown: true} = system, attrs) do
    attrs = fill_system_data(attrs) |> Map.put(:unknown, false)
    solar = solar_system_id(attrs)

    target =
      if is_integer(solar) and solar > 0 do
        get_system_by_solar(state, system.mask_id, solar)
      end

    if is_struct(target, MapSystem) and target.id != system.id do
      {{:ok, target}, merge_demo_system(state, system, target)}
    else
      apply_system_update(state, system, attrs)
    end
  end

  def update_system(%State{} = state, %MapSystem{} = system, attrs) do
    attrs = if solar_changed?(system, attrs), do: fill_system_data(attrs), else: attrs
    apply_system_update(state, system, attrs)
  end

  defp apply_system_update(state, system, attrs) do
    case Ecto.Changeset.apply_action(MapSystem.changeset(system, attrs), :update) do
      {:ok, updated} ->
        updated = %{updated | updated_at: now()}
        {state, updated} = ensure_jita_notes(state, updated)
        {{:ok, updated}, replace_system(state, updated)}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  defp solar_changed?(system, attrs) do
    solar = solar_system_id(attrs)
    is_integer(solar) and solar > 0 and solar != system.solar_system_id
  end

  defp merge_demo_system(%State{} = state, %MapSystem{} = source, %MapSystem{} = target) do
    signatures =
      state.signatures
      |> Enum.reduce([], fn signature, acc ->
        cond do
          signature.map_system_id != source.id ->
            [signature | acc]

          Enum.any?(
            state.signatures,
            &(&1.map_system_id == target.id and &1.sig_id == signature.sig_id)
          ) ->
            acc

          true ->
            [%{signature | map_system_id: target.id} | acc]
        end
      end)
      |> Enum.reverse()

    comments =
      Enum.map(state.comments, fn comment ->
        if comment.map_system_id == source.id,
          do: %{comment | map_system_id: target.id},
          else: comment
      end)

    connections =
      state.connections
      |> Enum.reject(fn conn ->
        conn.from_system_id == source.id or conn.to_system_id == source.id
      end)
      |> then(fn kept ->
        Enum.reduce(state.connections, kept, fn conn, acc ->
          if conn.from_system_id != source.id and conn.to_system_id != source.id do
            acc
          else
            from_id =
              if conn.from_system_id == source.id, do: target.id, else: conn.from_system_id

            to_id = if conn.to_system_id == source.id, do: target.id, else: conn.to_system_id

            duplicate? =
              from_id == to_id or
                Enum.any?(acc, fn other ->
                  other.mask_id == conn.mask_id and
                    ((other.from_system_id == from_id and other.to_system_id == to_id) or
                       (other.from_system_id == to_id and other.to_system_id == from_id))
                end)

            if duplicate? do
              acc
            else
              [
                %{
                  conn
                  | from_system_id: from_id,
                    to_system_id: to_id,
                    from_system: get_system(state, from_id),
                    to_system: get_system(state, to_id)
                }
                | acc
              ]
            end
          end
        end)
      end)

    %{
      state
      | systems: Enum.reject(state.systems, &(&1.id == source.id)),
        signatures: signatures,
        comments: comments,
        connections: connections,
        stats: Enum.reject(state.stats, &(&1.map_system_id == source.id))
    }
  end

  def put_view_positions(%State{} = state, %ChainMap{id: map_id}, positions) do
    stored =
      Enum.reduce(positions, %{}, fn {system_id, %{x: x, y: y}}, acc ->
        Map.put(acc, system_id, %{x: x, y: y})
      end)

    {{:ok, nil}, %{state | view_positions: Map.put(state.view_positions, map_id, stored)}}
  end

  def unhide_systems(%State{} = state, ids) do
    id_set = MapSet.new(ids)
    now = now()

    systems =
      Enum.map(state.systems, fn system ->
        if MapSet.member?(id_set, system.id) and system.hidden_at do
          %{system | hidden_at: nil, updated_at: now}
        else
          system
        end
      end)

    {{:ok, state}, %{state | systems: systems}}
  end

  defp unhide_component(state, mask_id, ids) do
    ids
    |> Enum.reduce(MapSet.new(), fn id, acc ->
      MapSet.union(acc, reachable_ids(state, mask_id, id))
    end)
    |> MapSet.to_list()
    |> then(&unhide_systems(state, &1))
  end

  def delete_system(%State{} = state, %MapSystem{} = system) do
    state = %{
      state
      | systems: Enum.reject(state.systems, &(&1.id == system.id)),
        connections:
          Enum.reject(
            state.connections,
            &(&1.from_system_id == system.id or &1.to_system_id == system.id)
          ),
        signatures: Enum.reject(state.signatures, &(&1.map_system_id == system.id)),
        comments: Enum.reject(state.comments, &(&1.map_system_id == system.id)),
        stats: Enum.reject(state.stats, &(&1.map_system_id == system.id))
    }

    {{:ok, system}, state}
  end

  def upsert_connection(%State{} = state, mask_id, system_a_id, system_b_id, attrs \\ %{}) do
    case connection_between(state, mask_id, system_a_id, system_b_id) do
      %MapConnection{} = conn ->
        attrs = Map.merge(attrs, %{mask_id: mask_id})

        case Ecto.Changeset.apply_action(MapConnection.changeset(conn, attrs), :update) do
          {:ok, updated} ->
            updated = %{updated | updated_at: now()}
            {_, state} = unhide_component(state, mask_id, [system_a_id, system_b_id])
            {{:ok, updated, false}, replace_connection(state, updated)}

          {:error, changeset} ->
            {{:error, changeset}, state}
        end

      nil ->
        attrs =
          Map.merge(attrs, %{
            mask_id: mask_id,
            from_system_id: system_a_id,
            to_system_id: system_b_id
          })

        case Ecto.Changeset.apply_action(
               MapConnection.changeset(%MapConnection{}, attrs),
               :insert
             ) do
          {:ok, conn} ->
            {id, state} = State.take_id(state)
            now = now()

            conn = %{
              conn
              | id: id,
                from_system: get_system(state, system_a_id),
                to_system: get_system(state, system_b_id),
                inserted_at: now,
                updated_at: now
            }

            {_, state} = unhide_component(state, mask_id, [system_a_id, system_b_id])
            {{:ok, conn, true}, %{state | connections: state.connections ++ [conn]}}

          {:error, changeset} ->
            {{:error, changeset}, state}
        end
    end
  end

  def update_connection(%State{} = state, %MapConnection{} = connection, attrs) do
    case Ecto.Changeset.apply_action(MapConnection.changeset(connection, attrs), :update) do
      {:ok, updated} ->
        updated = %{updated | updated_at: now()}
        {{:ok, updated}, replace_connection(state, updated)}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_connection(%State{} = state, %MapConnection{} = connection) do
    {{:ok, connection},
     %{state | connections: Enum.reject(state.connections, &(&1.id == connection.id))}}
  end

  def sync_signature_to_connections(
        %State{} = state,
        %ChainMap{} = map,
        %MapSystem{} = system,
        old_code,
        new_code
      )
      when is_binary(new_code) do
    now = now()

    connections =
      Enum.map(state.connections, fn conn ->
        if conn.mask_id == map.mask_id and
             (conn.from_system_id == system.id or conn.to_system_id == system.id) and
             (conn.hole_type in [nil, ""] or (not is_nil(old_code) and conn.hole_type == old_code)) do
          %{conn | hole_type: new_code, updated_at: now}
        else
          conn
        end
      end)

    {{:ok, state}, %{state | connections: connections}}
  end

  def sync_signature_to_connections(%State{} = state, _map, _system, _old_code, _new_code) do
    {{:ok, state}, state}
  end

  def upsert_signatures(
        %State{} = state,
        %MapSystem{} = system,
        entries,
        %Character{} = character
      ) do
    now = now()

    Enum.reduce(entries, {0, 0, state}, fn entry, {added, updated, state} ->
      case Enum.find(
             state.signatures,
             &(&1.map_system_id == system.id and &1.sig_id == entry.sig_id)
           ) do
        nil ->
          attrs =
            entry
            |> SigParser.scan_insert_attrs(now)
            |> Map.merge(%{
              map_system_id: system.id,
              created_by_id: character.id,
              updated_by_id: character.id
            })

          case build_signature(state, attrs, character) do
            {{:ok, signature}, state} ->
              {added + 1, updated, add_signature(state, signature)}

            {_error, state} ->
              {added, updated, state}
          end

        signature ->
          case SigParser.scan_update_attrs(signature, entry, now) do
            :skip ->
              {added, updated, state}

            attrs ->
              attrs = Map.put(attrs, :updated_by_id, character.id)

              case Ecto.Changeset.apply_action(Signature.changeset(signature, attrs), :update) do
                {:ok, updated_signature} ->
                  {added, updated + 1,
                   replace_signature(state, %{updated_signature | updated_at: now})}

                {:error, _changeset} ->
                  {added, updated, state}
              end
          end
      end
    end)
    |> then(fn {added, updated, state} -> {{added, updated}, state} end)
  end

  def ensure_wormhole_signature(%State{} = state, %MapSystem{} = target, request, character) do
    signatures = Enum.filter(state.signatures, &(&1.map_system_id == target.id))

    case WormholeSignatures.counterpart(target, signatures, request, character_id(character)) do
      {:existing, signature} ->
        {{:ok, signature}, state}

      {:create, attrs} ->
        case Ecto.Changeset.apply_action(Signature.changeset(%Signature{}, attrs), :insert) do
          {:ok, signature} ->
            {id, state} = State.take_id(state)
            now = now()

            signature = %{
              signature
              | id: id,
                created_by: character,
                updated_by: character,
                inserted_at: signature.inserted_at || now,
                updated_at: now
            }

            {{:ok, signature}, add_signature(state, signature)}

          {:error, changeset} ->
            {{:error, changeset}, state}
        end
    end
  end

  defp character_id(%Character{id: id}), do: id
  defp character_id(_character), do: nil

  def create_signature(%State{} = state, %MapSystem{} = system, attrs, %Character{} = character) do
    attrs =
      attrs
      |> with_expires_at()
      |> Map.merge(%{
        map_system_id: system.id,
        created_by_id: character.id,
        updated_by_id: character.id
      })

    case build_signature(state, attrs, character) do
      {{:ok, signature}, state} ->
        {{:ok, signature}, add_signature(state, signature)}

      {{:error, changeset}, state} ->
        {{:error, changeset}, state}
    end
  end

  def update_signature(
        %State{} = state,
        %Signature{} = signature,
        attrs,
        %Character{} = character
      ) do
    attrs = with_expires_at(attrs, signature)

    case Ecto.Changeset.apply_action(
           Signature.changeset(signature, Map.put(attrs, :updated_by_id, character.id)),
           :update
         ) do
      {:ok, updated} ->
        updated = %{updated | updated_at: now()}
        {{:ok, updated}, replace_signature(state, updated)}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_signature(%State{} = state, %Signature{} = signature, _character \\ nil) do
    paired =
      signature
      |> paired_signatures(state)

    ids = MapSet.new([signature.id | Enum.map(paired, & &1.id)])

    {{:ok, signature},
     %{state | signatures: Enum.reject(state.signatures, &MapSet.member?(ids, &1.id))}}
  end

  def sync_map_after_signature_change(%State{} = state, %MapSystem{} = system, deleted_signatures)
      when is_list(deleted_signatures) do
    {dropped, state} = drop_connections_for_signatures(state, system, deleted_signatures)
    {linked, state} = auto_link_wormholes(state, system, dropped_pair_keys(dropped))
    {state, _} = ensure_unknown_nodes(state, system)
    state = delete_unlinked_unknowns(state, system.mask_id)

    candidates =
      (dropped |> Enum.flat_map(fn {conn, _, _} -> [conn.from_system_id, conn.to_system_id] end)) ++
        (linked |> Enum.flat_map(fn conn -> [conn.from_system_id, conn.to_system_id] end))

    {orphans, state} = hide_orphan_systems(state, system.mask_id, Enum.uniq(candidates))
    {detached, state} = hide_detached_systems(state, system.mask_id)
    {_result, state} = reconcile_mask(state, system.mask_id)

    {{length(dropped), length(linked), orphans + detached}, state}
  end

  def reconcile_mask(%State{} = state, mask_id) do
    {pruned, state} = drop_linked_placeholders(state, mask_id)
    state = delete_unlinked_unknowns(state, mask_id)
    {unhidden, state} = unhide_reachable(state, mask_id)
    {stale, state} = prune_stale_detached_systems(state, mask_id)

    {%{pruned: pruned, unhidden: unhidden, stale: stale}, state}
  end

  def prune_stale_detached_systems(%State{} = state, mask_id) do
    systems = Enum.filter(state.systems, &(&1.mask_id == mask_id))

    home_solars =
      state.maps
      |> Enum.filter(&(&1.mask_id == mask_id and not is_nil(&1.home_solar_system_id)))
      |> Enum.map(& &1.home_solar_system_id)
      |> MapSet.new()

    home_ids =
      for system <- systems, MapSet.member?(home_solars, system.solar_system_id), do: system.id

    occupied =
      state
      |> occupants(mask_id)
      |> MapSet.new(& &1.system_id)

    keep =
      connected_system_ids(state, mask_id)
      |> MapSet.new()
      |> MapSet.union(MapSet.new(content_system_ids(state, mask_id)))
      |> MapSet.union(occupied)
      |> MapSet.union(MapSet.new(home_ids))

    stale_ids =
      for system <- systems,
          system.detached,
          not MapSet.member?(keep, system.id),
          not MapSet.member?(home_solars, system.solar_system_id),
          do: system.id

    case stale_ids do
      [] ->
        {0, state}

      ids ->
        set = MapSet.new(ids)

        state = %{
          state
          | systems: Enum.reject(state.systems, &MapSet.member?(set, &1.id)),
            signatures: Enum.reject(state.signatures, &MapSet.member?(set, &1.map_system_id)),
            comments: Enum.reject(state.comments, &MapSet.member?(set, &1.map_system_id)),
            stats: Enum.reject(state.stats, &MapSet.member?(set, &1.map_system_id)),
            view_positions:
              Map.new(state.view_positions, fn {map_id, positions} ->
                {map_id, Map.drop(positions, ids)}
              end)
        }

        {length(ids), state}
    end
  end

  def create_comment(%State{} = state, %MapSystem{} = system, attrs, character \\ nil) do
    character_id = if is_struct(character, Character), do: character.id, else: nil
    mask = mask_for_system(state, system)

    attrs =
      attrs
      |> normalize_attrs()
      |> Map.merge(%{
        map_system_id: system.id,
        character_id: character_id,
        updated_by_id: character_id,
        mask_id: mask && mask.id
      })

    case Ecto.Changeset.apply_action(Comment.changeset(%Comment{}, attrs), :insert) do
      {:ok, comment} ->
        {id, state} = State.take_id(state)
        now = now()

        comment = %{
          comment
          | id: id,
            character: if(is_struct(character, Character), do: character),
            updated_by: if(is_struct(character, Character), do: character),
            mask: mask,
            inserted_at: now,
            updated_at: now
        }

        {{:ok, comment}, %{state | comments: state.comments ++ [comment]}}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def update_comment(%State{} = state, %Comment{} = comment, attrs, character \\ nil) do
    attrs =
      attrs
      |> then(fn attrs ->
        if is_struct(character, Character),
          do: Map.put(attrs, :updated_by_id, character.id),
          else: attrs
      end)
      |> then(fn attrs ->
        if Map.has_key?(attrs, :body) or Map.has_key?(attrs, "body"),
          do: Map.put(attrs, :edited, true),
          else: attrs
      end)

    case Ecto.Changeset.apply_action(Comment.changeset(comment, attrs), :update) do
      {:ok, updated} ->
        updated = %{
          updated
          | updated_at: now(),
            updated_by:
              if(is_struct(character, Character), do: character, else: updated.updated_by)
        }

        {{:ok, updated}, replace_comment(state, updated)}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  def delete_comment(%State{} = state, %Comment{} = comment, _character \\ nil) do
    {{:ok, comment}, %{state | comments: Enum.reject(state.comments, &(&1.id == comment.id))}}
  end

  defp build_signature(state, attrs, character) do
    attrs = Map.merge(attrs, %{created_by_id: character.id})

    case Ecto.Changeset.apply_action(Signature.changeset(%Signature{}, attrs), :insert) do
      {:ok, signature} ->
        {id, state} = State.take_id(state)
        now = now()

        signature = %{
          signature
          | id: id,
            created_by: character,
            updated_by: character,
            inserted_at: signature.inserted_at || now,
            updated_at: now
        }

        {{:ok, signature}, state}

      {:error, changeset} ->
        {{:error, changeset}, state}
    end
  end

  defp add_signature(state, signature), do: %{state | signatures: state.signatures ++ [signature]}

  defp replace_signature(state, signature),
    do: %{
      state
      | signatures:
          Enum.map(state.signatures, &if(&1.id == signature.id, do: signature, else: &1))
    }

  defp replace_comment(state, comment),
    do: %{
      state
      | comments: Enum.map(state.comments, &if(&1.id == comment.id, do: comment, else: &1))
    }

  defp replace_system(state, system),
    do: %{state | systems: Enum.map(state.systems, &if(&1.id == system.id, do: system, else: &1))}

  defp replace_connection(state, conn),
    do: %{
      state
      | connections: Enum.map(state.connections, &if(&1.id == conn.id, do: conn, else: &1))
    }

  defp replace_character(state, character) do
    members =
      Map.new(state.members, fn {mask_id, members} ->
        {mask_id, Enum.map(members, &if(&1.id == character.id, do: character, else: &1))}
      end)

    characters =
      Enum.map(state.characters, &if(&1.id == character.id, do: character, else: &1))

    current =
      if state.character && state.character.id == character.id,
        do: character,
        else: state.character

    %{
      state
      | characters: characters,
        character: current,
        members: members
    }
  end

  defp find_account_character(%State{} = state, id) do
    Enum.find(state.characters, &(&1.id == id)) || find_character(state, id)
  end

  defp add_character_to_masks(%State{} = state, %Character{} = character) do
    members =
      Enum.reduce(state.masks, state.members, fn mask, members ->
        if character_belongs_to_mask?(mask, character) do
          Map.update(members, mask.id, [character], fn current ->
            if Enum.any?(current, &(&1.id == character.id)),
              do: current,
              else: current ++ [character]
          end)
        else
          members
        end
      end)

    %{state | members: members}
  end

  defp character_belongs_to_mask?(%Mask{kind: kind}, _character)
       when kind in ["personal", "public"], do: true

  defp character_belongs_to_mask?(%Mask{kind: "corporation", eve_owner_id: owner}, character) do
    character.corporation_id == owner
  end

  defp character_belongs_to_mask?(%Mask{kind: "alliance", eve_owner_id: owner}, character) do
    character.alliance_id == owner
  end

  defp character_belongs_to_mask?(_mask, _character), do: false

  defp paired_signatures(%Signature{site_type: "wormhole"} = signature, state) do
    with code when not is_nil(code) <- SigParser.wormhole_code(signature.type_name),
         %MapSystem{} = system <- get_system(state, signature.map_system_id),
         %MapConnection{} = connection <- connection_for_code(state, system, code) do
      peer_id =
        if connection.from_system_id == system.id,
          do: connection.to_system_id,
          else: connection.from_system_id

      state.signatures
      |> Enum.filter(
        &(&1.map_system_id == peer_id and &1.site_type == "wormhole" and
            SigParser.wormhole_code(&1.type_name) == code)
      )
    else
      _ -> []
    end
  end

  defp paired_signatures(_signature, _state), do: []

  defp connection_for_code(state, system, code) do
    Enum.find(state.connections, fn conn ->
      conn.mask_id == system.mask_id and conn.hole_type == code and
        (conn.from_system_id == system.id or conn.to_system_id == system.id)
    end)
  end

  defp drop_connections_for_signatures(state, system, deleted_signatures) do
    connections = connections_for(state, system)
    keys = dropped_hole_keys(state, system, deleted_signatures)

    untyped =
      Enum.count(deleted_signatures, fn signature ->
        signature.site_type == "wormhole" and SigParser.hole_code(signature.type_name) == nil
      end)

    typed =
      Enum.filter(connections, fn conn ->
        MapSet.member?(keys, normalize_hole_type(conn.hole_type))
      end)

    untyped_drops =
      connections
      |> Enum.filter(&placeholder_endpoint?(state, &1, system.id))
      |> Enum.filter(&(normalize_hole_type(&1.hole_type) == ""))
      |> Enum.sort_by(& &1.id)
      |> Enum.take(untyped)

    dropped = Enum.uniq_by(typed ++ untyped_drops, & &1.id)
    ids = MapSet.new(dropped, & &1.id)

    {Enum.map(dropped, fn conn ->
       {conn, get_system(state, conn.from_system_id), get_system(state, conn.to_system_id)}
     end), %{state | connections: Enum.reject(state.connections, &MapSet.member?(ids, &1.id))}}
  end

  defp connections_for(state, system) do
    Enum.filter(state.connections, fn conn ->
      conn.mask_id == system.mask_id and
        (conn.from_system_id == system.id or conn.to_system_id == system.id)
    end)
  end

  defp dropped_hole_keys(state, system, deleted_signatures) do
    deleted =
      deleted_signatures
      |> Enum.filter(&(&1.site_type == "wormhole"))
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    remaining =
      state.signatures
      |> Enum.filter(&(&1.map_system_id == system.id and &1.site_type == "wormhole"))
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    MapSet.difference(deleted, remaining)
  end

  defp normalize_hole_type(nil), do: ""

  defp normalize_hole_type(value) do
    value |> to_string() |> String.trim() |> String.upcase()
  end

  defp auto_link_wormholes(state, system, excluded_pairs) do
    others =
      state.signatures
      |> Enum.filter(
        &(&1.site_type == "wormhole" and
            &1.map_system_id != system.id and
            (get_system(state, &1.map_system_id) || %{mask_id: nil}).mask_id == system.mask_id)
      )

    targets =
      state.signatures
      |> Enum.filter(&(&1.map_system_id == system.id and &1.site_type == "wormhole"))
      |> Enum.flat_map(&Links.link_targets(&1, others))
      |> Enum.uniq_by(& &1.map_system_id)
      |> Enum.reject(fn target ->
        MapSet.member?(
          excluded_pairs,
          Links.pair_key(
            system.id,
            target.map_system_id,
            SigParser.wormhole_code(target.type_name)
          )
        )
      end)
      |> Enum.filter(fn target ->
        case connection_between(state, system.mask_id, system.id, target.map_system_id) do
          nil -> true
          conn -> conn.hole_type in [nil, ""]
        end
      end)

    Enum.reduce(targets, {[], state}, fn target, {linked, state} ->
      code = SigParser.wormhole_code(target.type_name)

      cond do
        connection_between(state, system.mask_id, system.id, target.map_system_id) != nil ->
          {{:ok, conn, _created?}, state} =
            upsert_connection(state, system.mask_id, system.id, target.map_system_id, %{
              hole_type: code
            })

          {[conn | linked], state}

        placeholder =
            placeholder_connection(state, system.id, code) ||
              placeholder_connection(state, target.map_system_id, code) ->
          now = now()

          repointed = %{
            placeholder
            | from_system_id: system.id,
              to_system_id: target.map_system_id,
              updated_at: now
          }

          {[repointed | linked], replace_connection(state, repointed)}

        true ->
          {{:ok, conn, _created?}, state} =
            upsert_connection(state, system.mask_id, system.id, target.map_system_id, %{
              hole_type: code
            })

          {[conn | linked], state}
      end
    end)
    |> then(fn {linked, state} -> {Enum.reverse(linked), state} end)
  end

  defp placeholder_connection(state, system_id, code) when is_binary(code) do
    Enum.find(state.connections, fn conn ->
      conn.hole_type == code and
        (conn.from_system_id == system_id or conn.to_system_id == system_id) and
        placeholder_endpoint?(state, conn, system_id)
    end)
  end

  defp placeholder_connection(_state, _system_id, _code), do: nil

  defp placeholder_endpoint?(state, conn, system_id) do
    peer_id =
      if conn.from_system_id == system_id, do: conn.to_system_id, else: conn.from_system_id

    case get_system(state, peer_id) do
      %MapSystem{unknown: true} -> true
      _ -> false
    end
  end

  defp dropped_pair_keys(dropped) do
    MapSet.new(dropped, fn {conn, _, _} ->
      Links.pair_key(conn.from_system_id, conn.to_system_id, conn.hole_type)
    end)
  end

  defp ensure_unknown_nodes(state, %MapSystem{} = system) do
    view = List.first(state.maps)

    signatures =
      state.signatures
      |> Enum.filter(&(&1.map_system_id == system.id and &1.site_type == "wormhole"))

    keys =
      signatures
      |> Enum.map(&SigParser.hole_code(&1.type_name))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.reject(&MapSet.member?(connection_codes(state, system), &1))

    untyped =
      signatures
      |> Enum.filter(&(SigParser.hole_code(&1.type_name) == nil))
      |> Enum.count(&(not untyped_paired?(state, system, &1)))

    existing = placeholder_connections(state, system)

    {created, taken, state} =
      Enum.reduce(keys, {0, MapSet.new(), state}, fn key, {created, taken, state} ->
        case Enum.find(existing, &(normalize_hole_type(&1.hole_type) == key)) do
          %MapConnection{} = conn ->
            {created, MapSet.put(taken, conn.id), state}

          nil ->
            case Enum.find(existing, fn conn ->
                   normalize_hole_type(conn.hole_type) == "" and
                     not MapSet.member?(taken, conn.id)
                 end) do
              %MapConnection{} = conn ->
                updated = %{conn | hole_type: key, updated_at: now()}
                {created, MapSet.put(taken, conn.id), replace_connection(state, updated)}

              nil ->
                {placeholder, state} = add_unknown_system(state, view)

                if placeholder do
                  {{:ok, conn, _created?}, state} =
                    upsert_connection(state, system.mask_id, system.id, placeholder.id, %{
                      hole_type: key
                    })

                  {created + 1, MapSet.put(taken, conn.id), state}
                else
                  {created, taken, state}
                end
            end
        end
      end)

    placeholders =
      existing
      |> Enum.reject(&MapSet.member?(taken, &1.id))
      |> Enum.filter(&(normalize_hole_type(&1.hole_type) == ""))

    excess = length(placeholders) - untyped

    {created, state} =
      cond do
        excess > 0 ->
          ids =
            placeholders
            |> Enum.sort_by(& &1.id, :desc)
            |> Enum.take(excess)
            |> MapSet.new(& &1.id)

          {created,
           %{state | connections: Enum.reject(state.connections, &MapSet.member?(ids, &1.id))}}

        excess < 0 ->
          Enum.reduce(1..-excess, {created, state}, fn _, {created, state} ->
            {placeholder, state} = add_unknown_system(state, view)

            if placeholder do
              {{:ok, _conn, _created?}, state} =
                upsert_connection(state, system.mask_id, system.id, placeholder.id, %{
                  hole_type: nil
                })

              {created + 1, state}
            else
              {created, state}
            end
          end)

        true ->
          {created, state}
      end

    {state, created}
  end

  defp placeholder_connections(state, system) do
    state.connections
    |> Enum.filter(&(&1.mask_id == system.mask_id))
    |> Enum.filter(fn conn ->
      (conn.from_system_id == system.id and unknown_system?(state, conn.to_system_id)) or
        (conn.to_system_id == system.id and unknown_system?(state, conn.from_system_id))
    end)
  end

  defp connection_codes(state, system) do
    state.connections
    |> Enum.filter(fn conn ->
      conn.mask_id == system.mask_id and
        (conn.from_system_id == system.id or conn.to_system_id == system.id)
    end)
    |> Enum.map(&normalize_hole_type(&1.hole_type))
    |> MapSet.new()
  end

  defp untyped_paired?(state, system, signature) do
    state.connections
    |> Enum.filter(fn conn ->
      conn.mask_id == system.mask_id and
        (conn.from_system_id == system.id or conn.to_system_id == system.id) and
        conn.hole_type in [nil, ""]
    end)
    |> Enum.map(fn conn ->
      if conn.from_system_id == system.id, do: conn.to_system_id, else: conn.from_system_id
    end)
    |> Enum.any?(fn peer_id ->
      state.signatures
      |> Enum.any?(
        &(&1.map_system_id == peer_id and &1.site_type == "wormhole" and
            &1.sig_id == signature.sig_id and SigParser.hole_code(&1.type_name) == nil)
      )
    end)
  end

  defp unknown_system?(state, system_id) do
    case get_system(state, system_id) do
      %MapSystem{unknown: true} -> true
      _ -> false
    end
  end

  defp add_unknown_system(state, view) do
    add_system_to_map(
      state,
      view,
      %{unknown: true, solar_system_id: 0, name: "unknown", x: 460.0, y: 300.0},
      fill?: false
    )
    |> case do
      {{:ok, system}, state} -> {system, state}
      {_error, state} -> {nil, state}
    end
  end

  defp delete_unlinked_unknowns(state, mask_id) do
    connected = connected_system_ids(state, mask_id)

    %{
      state
      | systems:
          Enum.reject(
            state.systems,
            &(&1.mask_id == mask_id and &1.unknown and not MapSet.member?(connected, &1.id))
          )
    }
  end

  defp hide_orphan_systems(state, mask_id, candidate_ids) do
    connected = connected_system_ids(state, mask_id)

    home_solars =
      state.maps
      |> Enum.filter(&(&1.mask_id == mask_id and not is_nil(&1.home_solar_system_id)))
      |> Enum.map(& &1.home_solar_system_id)

    hide =
      state.systems
      |> Enum.filter(
        &(&1.mask_id == mask_id and is_nil(&1.hidden_at) and not &1.detached and
            &1.id in candidate_ids and not MapSet.member?(connected, &1.id) and
            &1.solar_system_id not in home_solars)
      )

    ids = MapSet.new(hide, & &1.id)
    now = now()

    systems =
      Enum.map(state.systems, fn system ->
        if MapSet.member?(ids, system.id),
          do: %{system | hidden_at: now, updated_at: now},
          else: system
      end)

    {length(hide), %{state | systems: systems}}
  end

  defp hide_detached_systems(state, mask_id) do
    homes =
      state.maps
      |> Enum.filter(&(&1.mask_id == mask_id))
      |> Enum.map(&home_system_id(state, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    if homes == [] do
      {0, state}
    else
      reachable =
        Enum.reduce(homes, MapSet.new(), fn home_id, acc ->
          MapSet.union(acc, reachable_ids(state, mask_id, home_id))
        end)

      now = now()

      hide =
        state.systems
        |> Enum.filter(
          &(&1.mask_id == mask_id and is_nil(&1.hidden_at) and not &1.detached and
              not MapSet.member?(reachable, &1.id))
        )

      ids = MapSet.new(hide, & &1.id)

      systems =
        Enum.map(state.systems, fn system ->
          if MapSet.member?(ids, system.id),
            do: %{system | hidden_at: now, updated_at: now},
            else: system
        end)

      {length(hide), %{state | systems: systems}}
    end
  end

  defp connected_system_ids(state, mask_id) do
    state.connections
    |> Enum.filter(&(&1.mask_id == mask_id))
    |> Enum.flat_map(fn conn -> [conn.from_system_id, conn.to_system_id] end)
    |> MapSet.new()
  end

  defp drop_linked_placeholders(state, mask_id) do
    connections = Enum.filter(state.connections, &(&1.mask_id == mask_id))

    real_codes =
      Enum.reduce(connections, %{}, fn conn, acc ->
        key = normalize_hole_type(conn.hole_type)

        if key == "" or unknown_system?(state, conn.from_system_id) or
             unknown_system?(state, conn.to_system_id) do
          acc
        else
          acc
          |> Map.update(conn.from_system_id, MapSet.new([key]), &MapSet.put(&1, key))
          |> Map.update(conn.to_system_id, MapSet.new([key]), &MapSet.put(&1, key))
        end
      end)

    duplicates =
      Enum.filter(connections, fn conn ->
        key = normalize_hole_type(conn.hole_type)
        system_id = known_placeholder_peer(state, conn)

        key != "" and not is_nil(system_id) and
          MapSet.member?(Map.get(real_codes, system_id, MapSet.new()), key)
      end)

    ids = MapSet.new(duplicates, & &1.id)

    {length(duplicates),
     %{state | connections: Enum.reject(state.connections, &MapSet.member?(ids, &1.id))}}
  end

  defp known_placeholder_peer(state, conn) do
    from_unknown? = unknown_system?(state, conn.from_system_id)
    to_unknown? = unknown_system?(state, conn.to_system_id)

    cond do
      from_unknown? and not to_unknown? -> conn.to_system_id
      to_unknown? and not from_unknown? -> conn.from_system_id
      true -> nil
    end
  end

  defp unhide_reachable(state, mask_id) do
    ids =
      state.maps
      |> Enum.filter(&(&1.mask_id == mask_id))
      |> Enum.map(&home_system_id(state, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()
      |> Enum.reduce(MapSet.new(), fn home_id, acc ->
        MapSet.union(acc, reachable_ids(state, mask_id, home_id))
      end)
      |> MapSet.to_list()

    id_set = MapSet.new(ids)
    now = now()

    hidden? = fn system ->
      system.mask_id == mask_id and MapSet.member?(id_set, system.id) and
        not is_nil(system.hidden_at)
    end

    count = Enum.count(state.systems, hidden?)

    systems =
      Enum.map(state.systems, fn system ->
        if hidden?.(system), do: %{system | hidden_at: nil, updated_at: now}, else: system
      end)

    {count, %{state | systems: systems}}
  end

  defp reachable_ids(state, mask_id, home_id) do
    adjacency =
      state.connections
      |> Enum.filter(&(&1.mask_id == mask_id))
      |> Enum.reduce(%{}, fn conn, acc ->
        acc
        |> Map.update(conn.from_system_id, [conn.to_system_id], &[conn.to_system_id | &1])
        |> Map.update(conn.to_system_id, [conn.from_system_id], &[conn.from_system_id | &1])
      end)

    bfs(:queue.from_list([home_id]), adjacency, MapSet.new([home_id]))
  end

  defp bfs(queue, adjacency, seen) do
    case :queue.out(queue) do
      {:empty, _} ->
        seen

      {{:value, id}, rest} ->
        {queue, seen} =
          Enum.reduce(Map.get(adjacency, id, []), {rest, seen}, fn neighbor, {q, s} ->
            if MapSet.member?(s, neighbor) do
              {q, s}
            else
              {:queue.in(neighbor, q), MapSet.put(s, neighbor)}
            end
          end)

        bfs(queue, adjacency, seen)
    end
  end

  defp home_system_id(_state, %ChainMap{home_solar_system_id: nil}), do: nil

  defp home_system_id(%State{} = state, %ChainMap{home_solar_system_id: solar, mask_id: mask_id}) do
    case get_system_by_solar(state, mask_id, solar) do
      %MapSystem{id: id} -> id
      nil -> nil
    end
  end

  defp put_system_data(attrs) do
    name = attrs[:name] || attrs["name"]

    attrs
    |> solar_system_id()
    |> Ztripwire.Systems.sde_attrs(name)
    |> Enum.reduce(attrs, fn {key, value}, acc ->
      if Map.has_key?(acc, key) or Map.has_key?(acc, to_string(key)),
        do: acc,
        else: Map.put(acc, key, value)
    end)
  end

  defp fill_system_data(attrs), do: attrs |> drop_empty() |> put_system_data()

  defp drop_empty(attrs) do
    Map.reject(attrs, fn {_key, value} -> is_nil(value) or value == "" or value == [] end)
  end

  defp solar_system_id(attrs), do: attrs[:solar_system_id] || attrs["solar_system_id"]

  defp ensure_jita_notes(state, %MapSystem{unknown: true} = system), do: {state, system}

  defp ensure_jita_notes(state, %MapSystem{} = system) do
    jita? =
      system.solar_system_id == 30_000_142 or
        String.downcase(system.name || "") == "jita"

    if jita? do
      existing =
        state.comments |> Enum.filter(&(&1.map_system_id == system.id)) |> Enum.map(& &1.body)

      bodies = Mapping.welcome_notes() |> Enum.reject(&(&1 in existing))
      now = now()
      mask = mask_for_system(state, system)

      {comments, state} =
        Enum.map_reduce(bodies, state, fn body, state ->
          {id, state} = State.take_id(state)

          comment = %Comment{
            id: id,
            map_system_id: system.id,
            character_id: state.character && state.character.id,
            character: state.character,
            mask_id: mask && mask.id,
            mask: mask,
            body: body,
            inserted_at: now,
            updated_at: now
          }

          {comment, state}
        end)

      {%{state | comments: state.comments ++ comments}, system}
    else
      {state, system}
    end
  end

  defp delete_chain(%State{} = state, mask_id) do
    system_ids =
      state.systems
      |> Enum.filter(&(&1.mask_id == mask_id))
      |> Enum.map(& &1.id)
      |> MapSet.new()

    %{
      state
      | maps: Enum.reject(state.maps, &(&1.mask_id == mask_id)),
        systems: Enum.reject(state.systems, &MapSet.member?(system_ids, &1.id)),
        connections: Enum.reject(state.connections, &(&1.mask_id == mask_id)),
        signatures: Enum.reject(state.signatures, &MapSet.member?(system_ids, &1.map_system_id)),
        comments: Enum.reject(state.comments, &MapSet.member?(system_ids, &1.map_system_id)),
        stats: Enum.reject(state.stats, &MapSet.member?(system_ids, &1.map_system_id))
    }
  end

  defp list_mask_corporations(%State{} = state, mask_id),
    do: Map.get(state.mask_corporations, mask_id, [])

  defp put_mask_corporations(%State{} = state, mask_id, rows),
    do: %{state | mask_corporations: Map.put(state.mask_corporations, mask_id, rows)}

  defp scope_mask_to_corporation(%Mask{kind: "custom"} = mask, corporation_id) do
    %{mask | kind: "corporation", eve_owner_id: corporation_id, owner_type: "corporation"}
  end

  defp scope_mask_to_corporation(
         %Mask{kind: "corporation", eve_owner_id: nil} = mask,
         corporation_id
       ) do
    %{mask | eve_owner_id: corporation_id, owner_type: "corporation"}
  end

  defp scope_mask_to_corporation(mask, _corporation_id), do: mask

  defp replace_mask(%State{} = state, %Mask{} = mask) do
    %{state | masks: Enum.map(state.masks, &if(&1.id == mask.id, do: mask, else: &1))}
  end

  defp find_character(%State{} = state, eve_id) do
    state.members
    |> Map.values()
    |> List.flatten()
    |> Kernel.++(characters(state))
    |> Kernel.++(state.character_pool)
    |> Enum.find(&(&1.eve_id == eve_id))
  end

  defp mask_for_system(%State{} = state, %MapSystem{mask_id: mask_id}) do
    get_mask(state, mask_id) || default_mask(state)
  end

  defp kind_rank("personal"), do: 0
  defp kind_rank("public"), do: 1
  defp kind_rank("corporation"), do: 2
  defp kind_rank("alliance"), do: 3
  defp kind_rank("custom"), do: 4
  defp kind_rank("demo"), do: 5
  defp kind_rank(_), do: 6

  defp layout_orientation(%Settings.UserSettings{map_layout: "top"}), do: "down"
  defp layout_orientation(%Settings.UserSettings{map_layout: "bottom"}), do: "up"
  defp layout_orientation(%Settings.UserSettings{map_layout: "left"}), do: "right"
  defp layout_orientation(%Settings.UserSettings{map_layout: "right"}), do: "left"

  defp layout_orientation(%Settings.UserSettings{map_layout: layout})
       when layout in ["down", "up", "left", "right"],
       do: layout

  defp layout_orientation(_settings), do: "down"

  defp layout_spacing(%Settings.UserSettings{node_spacing: spacing}) when is_number(spacing),
    do: spacing / 100

  defp layout_spacing(_settings), do: 1.0

  defp with_expires_at(attrs, existing \\ nil) do
    life_length =
      attrs[:life_length] || attrs["life_length"] || (existing && existing.life_length) || 259_200

    life_length =
      if is_binary(life_length) do
        case Integer.parse(life_length) do
          {number, ""} -> number
          _ -> 259_200
        end
      else
        life_length
      end

    scanned_at =
      attrs[:inserted_at] || attrs["inserted_at"] || (existing && existing.inserted_at) ||
        DateTime.utc_now() |> DateTime.to_naive() |> NaiveDateTime.truncate(:second)

    expires_at =
      attrs[:expires_at] || attrs["expires_at"] ||
        NaiveDateTime.add(scanned_at, life_length, :second)

    attrs |> Map.put(:life_length, life_length) |> Map.put(:expires_at, expires_at)
  end

  defp normalize_attrs(attrs) when is_map(attrs), do: attrs
  defp normalize_attrs(attrs) when is_list(attrs), do: Map.new(attrs)

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:second)
end
