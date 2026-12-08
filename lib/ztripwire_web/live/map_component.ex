defmodule ZtripwireWeb.MapComponent do
  use ZtripwireWeb, :live_component

  alias Ztripwire.Data
  alias Ztripwire.EveImages
  alias Ztripwire.Mapping
  alias Ztripwire.Signatures, as: SigParser
  alias Ztripwire.Wormholes

  import ZtripwireWeb.FormHelpers, only: [present: 1, parse_id: 1, custom_ship_name: 1]

  @occupant_tip_w 280
  @occupant_tip_max_w 560
  @occupant_char_w 7.0
  @occupant_tip_chrome 88
  @occupant_row_h 28
  @occupant_row_gap 4
  @occupant_tip_pad 8
  @occupant_badge_inset 6

  @edge_stable "#9aa4b2"
  @edge_frigate "#50d25a"
  @edge_destab "#f5b544"
  @edge_critical "#ff4747"
  @edge_gate "#6b7280"

  @legend_lines [
    %{id: "stable", label: "Stable", color: @edge_stable, width: "border-t-2", pattern: ""},
    %{
      id: "frigate",
      label: "Frigate (small hole)",
      color: @edge_frigate,
      width: "border-t",
      pattern: ""
    },
    %{
      id: "destab",
      label: "Mass destabilized",
      color: @edge_destab,
      width: "border-t-2",
      pattern: ""
    },
    %{
      id: "critical",
      label: "Mass critical",
      color: @edge_critical,
      width: "border-t-2",
      pattern: ""
    },
    %{
      id: "eol",
      label: "End of life (<4h)",
      color: @edge_critical,
      width: "border-t-2",
      pattern: "border-dashed"
    },
    %{
      id: "expiring",
      label: "Expiring (<1h)",
      color: @edge_critical,
      width: "border-t-2",
      pattern: "border-dotted"
    },
    %{
      id: "gate",
      label: "Stargate",
      color: @edge_gate,
      width: "border-t",
      pattern: "border-dashed"
    },
    %{
      id: "favorite",
      label: "Favorite route",
      color: @edge_stable,
      width: "border-t",
      pattern: "border-dashed"
    }
  ]

  def update(assigns, socket) do
    mask_id = Map.get(assigns, :mask_id)
    data = Map.get(assigns, :demo_state) || :db
    map = Map.get(assigns, :map)
    map_changed? = Map.get(socket.assigns, :pan_map_id) != (map && map.id)
    systems = Map.get_lazy(assigns, :systems, fn -> Data.list_visible_systems(data, mask_id) end)

    connections =
      Map.get_lazy(assigns, :connections, fn ->
        Data.list_connections_with_endpoints(data, mask_id)
      end)
      |> with_system_positions(systems)

    collapsed = collapse_set(assigns, systems)
    root_id = Mapping.chain_home_id(systems, map)
    layout_connections = Mapping.drawn_connections(chain_connection_pairs(systems, connections))
    hidden = Mapping.collapse_hidden_ids(systems, layout_connections, collapsed, root_id: root_id)

    counts =
      Mapping.collapse_hidden_counts(systems, layout_connections, collapsed, root_id: root_id)

    visible = Enum.reject(systems, &MapSet.member?(hidden, &1.id))

    leaves =
      assigns
      |> Map.get(:favorite_leaves, [])
      |> Enum.reject(fn leaf ->
        MapSet.member?(hidden, leaf.parent.id) or
          MapSet.member?(collapsed, leaf.parent.id)
      end)

    stats = Map.get_lazy(assigns, :stats, fn -> Data.list_system_stats(data, mask_id) end)

    occupants =
      assigns
      |> Map.get(:occupants, [])
      |> align_ephemeral_occupants(systems)

    wh_sigs = wormhole_sigs(data, mask_id)
    parents = Mapping.tree_parents(systems, layout_connections, root_id: root_id)
    root_ids = MapSet.new(for {id, nil} <- parents, do: id)
    signature_by_system = signature_by_system(connections, wh_sigs)

    footer_by_system =
      layout_connections
      |> footer_signature_by_system(parents, signature_by_system, wh_sigs)
      |> footer_entries(parents)

    groups = row_groups(visible)
    occupant_members = occupant_members(occupants)
    zoom = Mapping.zoom_for_scale(Map.get(assigns, :map_scale))
    {pan_x, pan_y} = Mapping.home_center(visible ++ Enum.map(leaves, & &1.system), map, zoom)
    {view_w, view_h} = Mapping.view_size(zoom)
    {node_w, node_h} = Mapping.node_size()

    {:ok,
     socket
     |> assign(assigns)
     |> assign(:chain_systems, systems)
     |> assign(:systems, visible)
     |> assign(:favorite_leaves, leaves)
     |> assign(:favorite_edges, favorite_edges(leaves))
     |> assign(:collapsed_ids, collapsed)
     |> assign(:hidden_counts, counts)
     |> assign(:hidden_count, MapSet.size(hidden))
     |> assign(:connections, connections)
     |> assign(:stats, stats)
     |> assign(:occupants, occupants)
     |> assign(:node_w, node_w)
     |> assign(:node_h, node_h)
     |> assign(:node_radius, node_radius(Map.get(assigns, :node_roundness), node_h))
     |> assign(:wh_sigs, wh_sigs)
     |> assign(:signature_by_system, signature_by_system)
     |> assign(:footer_by_system, footer_by_system)
     |> assign(:root_ids, root_ids)
     |> assign(
       :selected_name,
       Map.get(assigns, :selected_system_name) ||
         selected_name(visible, Map.get(assigns, :selected_system_id))
     )
     |> assign(:row_groups, groups)
     |> assign(:row_levels, row_levels(groups, visible, map))
     |> assign(:legend_lines, @legend_lines)
     |> assign(:occupant_members, occupant_members)
     |> assign(:pan_map_id, map && map.id)
     |> assign_pan(pan_x, pan_y, map_changed?)
     |> assign_new(:view_w, fn -> view_w end)
     |> assign_new(:view_h, fn -> view_h end)
     |> assign_new(:map_locked, fn -> false end)
     |> assign_new(:show_row_guides, fn -> true end)
     |> assign_new(:show_row_counts, fn -> true end)
     |> assign_new(:map_layout, fn -> "top" end)
     |> assign_new(:show_jump_lines, fn -> true end)
     |> assign_new(:show_line_glow, fn -> true end)
     |> assign_new(:show_node_badges, fn -> true end)
     |> assign_new(:show_favorites, fn -> false end)
     |> assign_new(:line_weight, fn -> 2 end)
     |> assign_new(:node_roundness, fn -> "oval" end)}
  end

  defp node_radius("square", _node_h), do: 0.0
  defp node_radius("rounded", node_h), do: node_h / 4
  defp node_radius(_roundness, node_h), do: node_h / 2

  defp assign_pan(socket, x, y, true), do: assign(socket, pan_x: x, pan_y: y)

  defp assign_pan(socket, x, y, false) do
    socket
    |> assign_new(:pan_x, fn -> x end)
    |> assign_new(:pan_y, fn -> y end)
  end

  defp node_text_offset(nil, node_h), do: node_h / 2 - 25.25
  defp node_text_offset(_footer, node_h), do: node_h / 2 - 35.25

  defp node_inset(radius), do: max(4, round(radius * 0.45))

  defp node_dot_x(node_w, radius), do: node_w - max(radius, 18.0) - 4.0

  defp node_star_pos(radius) do
    inset = Float.round(radius * 0.3 + 4, 1)
    {inset, Float.round(inset + 17, 1)}
  end

  defp node_star_x(radius), do: elem(node_star_pos(radius), 0)
  defp node_star_y(radius), do: elem(node_star_pos(radius), 1)

  defp collapse_set(assigns, systems) do
    collapsed = Map.get(assigns, :collapsed_system_ids) || MapSet.new()
    MapSet.intersection(MapSet.new(collapsed), MapSet.new(systems, & &1.id))
  end

  defp collapsed_badge(system_id, assigns) do
    case Map.get(Map.get(assigns, :hidden_counts) || %{}, system_id, 0) do
      0 ->
        nil

      count ->
        label = Integer.to_string(count)
        %{count: count, label: label, width: 21 + String.length(label) * 6}
    end
  end

  defp node_hint(count) do
    "#{count} #{if count == 1, do: "system", else: "systems"} hidden - double-click to expand"
  end

  defp system_count(visible, chain) do
    if length(visible) == length(chain) do
      "#{length(chain)} systems"
    else
      "#{length(visible)} / #{length(chain)} systems"
    end
  end

  def handle_event("toggle-collapse", %{"id" => id}, socket) do
    case parse_id(id) do
      nil -> :ok
      system_id -> send(self(), {:toggle_collapse, system_id})
    end

    {:noreply, socket}
  end

  def handle_event("select-system", %{"id" => id}, socket) do
    case parse_id(id) do
      nil -> :ok
      system_id -> send(self(), {:select_system, system_id})
    end

    {:noreply, socket}
  end

  def handle_event("select-solar-system", %{"solar" => solar}, socket) do
    case parse_id(solar) do
      nil -> :ok
      solar_system_id -> send(self(), {:select_solar_system, solar_system_id})
    end

    {:noreply, socket}
  end

  def handle_event("open-node-signature", %{"id" => id} = params, socket) do
    case parse_id(id) do
      nil ->
        {:noreply, socket}

      system_id ->
        signature =
          case parse_id(Map.get(params, "sig")) do
            nil ->
              Map.get(socket.assigns.signature_by_system, system_id) ||
                Map.get(socket.assigns.footer_by_system, system_id)

            signature_id ->
              %{id: signature_id}
          end

        send(self(), {:open_node_signature, system_id, signature && signature.id})
        {:noreply, socket}
    end
  end

  def handle_event("show-favorites", _params, socket) do
    send(self(), :show_favorites)
    {:noreply, socket}
  end

  def handle_event("toggle-map-lock", _params, socket) do
    send(self(), :toggle_map_lock)
    {:noreply, socket}
  end

  def handle_event("open-map-modal", _params, socket) do
    send(self(), :open_map_modal)
    {:noreply, socket}
  end

  def handle_event("new-map", _params, socket) do
    send(self(), {:new_map})
    {:noreply, socket}
  end

  def handle_event("switch-map", %{"id" => id}, socket) do
    case parse_id(id) do
      nil -> :ok
      map_id -> send(self(), {:switch_map, map_id})
    end

    {:noreply, socket}
  end

  def handle_event("map-layout", %{"layout" => layout}, socket) do
    send(self(), {:map_layout, layout})
    {:noreply, socket}
  end

  attr :position, :map, default: %{"x" => 0, "y" => 12, "w" => 12, "h" => 12}

  def render(assigns) do
    visible = visible_connections(assigns)
    cycle = Mapping.cycle_connection_ids(chain_connections(assigns))

    assigns =
      assigns
      |> assign(:visible_connections, visible)
      |> assign(
        :drawn_connections,
        Enum.reject(visible, fn {conn, _from, _to} -> MapSet.member?(cycle, conn.id) end)
      )
      |> assign(:loop_hint_ids, loop_hint_ids(visible, cycle))

    ~H"""
    <div
      id="map"
      class="grid-stack-item"
      gs-w={@position["w"]}
      gs-h={@position["h"] || 12}
      gs-x={@position["x"]}
      gs-y={@position["y"]}
      tabindex="0"
      phx-hook="GridWidget"
    >
      <div class="grid-stack-item-content bg-base-100 flex min-h-0 flex-col overflow-hidden">
        <ul class="list rounded-box shadow-md shrink-0">
          <li class="widget-header">
            <span id="chainTabs" class="join widget-header-tabs hidden sm:inline-flex">
              <button
                :for={tab <- Map.get(assigns, :maps, [])}
                class={[
                  "join-item btn btn-xs",
                  if(@map && @map.id == tab.id, do: "btn-primary", else: "btn-ghost")
                ]}
                title={tab.name}
                phx-click="switch-map"
                phx-value-id={tab.id}
                phx-target={@myself}
                disabled={@map_locked}
              >
                {tab.name}
              </button>
            </span>
            <button
              id="newTab"
              class="btn btn-ghost btn-xs hidden sm:inline-flex"
              title="New tab"
              phx-click="new-map"
              phx-target={@myself}
              disabled={@map_locked}
            >
              <.icon name="hero-plus" class="size-4" />
            </button>
            <details id="map-tabs-menu" class="dropdown sm:hidden">
              <summary
                id="map-tabs-menu-trigger"
                class="btn btn-ghost btn-xs"
                title="Map tabs"
                aria-label="Map tabs"
              >
                <.icon name="hero-plus" class="size-4" />
              </summary>
              <ul class="menu dropdown-content z-20 w-48 rounded-box bg-base-300 p-1 text-xs shadow">
                <li :for={tab <- Map.get(assigns, :maps, [])}>
                  <button
                    type="button"
                    class={if(@map && @map.id == tab.id, do: "active", else: "")}
                    aria-current={@map && @map.id == tab.id && "true"}
                    title={tab.name}
                    phx-click="switch-map"
                    phx-value-id={tab.id}
                    phx-target={@myself}
                    disabled={@map_locked}
                  >
                    <span class="badge badge-ghost badge-sm max-w-full truncate">{tab.name}</span>
                  </button>
                </li>
                <li>
                  <button
                    type="button"
                    phx-click="new-map"
                    phx-target={@myself}
                    disabled={@map_locked}
                  >
                    <.icon name="hero-plus" class="size-4" />
                    <span class="badge badge-ghost badge-sm">Add a tab</span>
                  </button>
                </li>
              </ul>
            </details>
            <span class="hidden opacity-30 sm:inline">|</span>
            <button
              id="map-edit"
              class="btn btn-ghost btn-xs"
              title="Edit map settings"
              phx-click="open-map-modal"
              phx-target={@myself}
              disabled={@map_locked}
            >
              <.icon name="hero-pencil" class="size-4" />
            </button>
            <button
              id="show-favorite"
              class="btn btn-ghost btn-xs"
              title={
                if @show_favorites,
                  do: "Hide favorite system routes",
                  else: "Show favorite system routes on the chain map"
              }
              phx-click="show-favorites"
              phx-target={@myself}
              aria-pressed={to_string(@show_favorites)}
              disabled={@map_locked}
            >
              <.icon
                name={if @show_favorites, do: "hero-star-solid", else: "hero-star"}
                class={["size-4", if(@show_favorites, do: "text-yellow-400")]}
              />
            </button>
            <button
              id="toggle-lock"
              class="btn btn-ghost btn-xs"
              title={if @map_locked, do: "Unlock map", else: "Lock map"}
              phx-click="toggle-map-lock"
              phx-target={@myself}
              data-locked={to_string(@map_locked)}
            >
              <.icon
                name={if @map_locked, do: "hero-lock-closed", else: "hero-lock-open"}
                class={if @map_locked, do: "size-4 text-active-accent", else: "size-4"}
              />
            </button>
            <details id="show-chainLegend" class="dropdown">
              <summary
                class="btn btn-ghost btn-xs"
                title="Chain legend: line states, node cues, statics and system classes"
              >
                <.icon name="hero-share" class="size-4" />
              </summary>
              <div
                id="chain-legend"
                class="dropdown-content z-10 max-h-[70vh] w-64 overflow-y-auto rounded bg-base-200 p-2 text-xs shadow"
              >
                <p class="font-semibold">Lines</p>
                <ul class="mt-1 space-y-1">
                  <li
                    :for={line <- @legend_lines}
                    id={"legend-#{line.id}"}
                    class="flex items-center gap-2"
                  >
                    <span
                      class={["inline-block w-6 shrink-0", line.width, line.pattern]}
                      style={"border-color: #{line.color}"}
                    ></span>
                    <span>{line.label}</span>
                  </li>
                </ul>
                <p class="mt-1 opacity-60">Line thickness follows known wormhole mass.</p>
                <p class="mt-2 font-semibold">Nodes</p>
                <ul class="mt-1 space-y-1">
                  <li id="legend-loop" class="flex items-center gap-2">
                    <span class="inline-block size-3 shrink-0 rounded border-2 border-dashed border-base-content/60"></span>
                    <span>Loop / duplicate system (glows)</span>
                  </li>
                  <li id="legend-collapsed" class="flex items-center gap-2">
                    <span class="badge badge-ghost badge-xs">3</span>
                    <span>Collapsed branch (double-click expands)</span>
                  </li>
                  <li id="legend-effect" class="flex items-center gap-2">
                    <.icon name="hero-bolt" class="size-3 shrink-0" />
                    <span>System effect</span>
                  </li>
                  <li id="legend-activity" class="flex items-center gap-2">
                    <span class="flex shrink-0 items-center gap-1">
                      <span class="size-1.5 rounded-full bg-info"></span>
                      <span class="size-1.5 rounded-full bg-error"></span>
                    </span>
                    <span>Jumps / kills</span>
                  </li>
                  <li id="legend-occupant" class="flex items-center gap-2">
                    <.icon name="hero-user" class="size-3 shrink-0" />
                    <span>Occupants (count when several)</span>
                  </li>
                  <li id="legend-selected" class="flex items-center gap-2">
                    <span class="inline-block size-3 shrink-0 rounded border-2 border-primary bg-primary/30"></span>
                    <span>Selected system</span>
                  </li>
                </ul>
                <p id="legend-statics" class="mt-2 font-semibold">Statics</p>
                <p class="max-w-56 opacity-60">
                  Badges show each static's destination class, e.g. C5; hover for the hole type.
                </p>
                <p id="legend-class" class="mt-2 font-semibold">System class</p>
                <p :for={cls <- Ztripwire.Systems.classes()} class="flex items-center gap-1">
                  <span
                    class="inline-block size-2.5 rounded-sm"
                    style={"background-color: #{Ztripwire.Systems.color(%{sys_class: cls})}"}
                  ></span>
                  {cls}
                </p>
              </div>
            </details>
            <span class="ml-auto hidden text-xs tabular-nums opacity-60 sm:inline">
              {system_count(@systems, @chain_systems)}
            </span>
            <button
              :if={@hidden_count > 0}
              id="expand-all"
              type="button"
              class="btn btn-ghost btn-xs"
              title="Expand every collapsed system"
              phx-click="expand-all"
            >
              <.icon name="hero-arrows-pointing-out" class="size-4" />
            </button>
            <button
              id="chain-zoom-out"
              type="button"
              class="btn btn-ghost btn-xs"
              title="Zoom out"
              phx-click={JS.dispatch("ztripwire:zoom-out", to: "#chain-map")}
              disabled={@map_locked}
            >
              <.icon name="hero-magnifying-glass-minus" class="size-4" />
            </button>
            <span
              id="chain-zoom-level"
              class="w-10 text-center text-xs tabular-nums opacity-60"
              title="Zoom level"
            >
              100%
            </span>
            <button
              id="chain-zoom-in"
              type="button"
              class="btn btn-ghost btn-xs"
              title="Zoom in"
              phx-click={JS.dispatch("ztripwire:zoom-in", to: "#chain-map")}
              disabled={@map_locked}
            >
              <.icon name="hero-magnifying-glass-plus" class="size-4" />
            </button>
            <button
              id="chain-zoom-reset"
              class="btn btn-ghost btn-xs hidden sm:inline-flex"
              title="Reset Zoom"
              phx-click="map-layout"
              phx-value-layout="default"
              phx-target={@myself}
              disabled={@map_locked}
            >
              Reset Zoom
            </button>
            <span
              :if={@selected_name}
              class="badge badge-primary badge-sm hidden sm:inline-flex"
            >
              {@selected_name}
            </span>
            <span
              class="badge badge-primary badge-sm ml-auto max-w-[9rem] truncate sm:hidden"
              title={Map.get(assigns, :map_name) || "Demo"}
            >
              {Map.get(assigns, :map_name) || "Demo"}
            </span>
          </li>
        </ul>
        <div class="relative min-h-0 w-full flex-1">
          <div
            :if={@show_row_guides}
            id="map-row-guides"
            class="pointer-events-none absolute inset-0 z-0"
            aria-hidden="true"
          >
            <div
              :for={{cy, _} <- @row_groups}
              data-guide-y={cy}
              class="absolute inset-x-0 border-t border-dashed border-base-content/20"
              style={"top: #{(cy - @pan_y) / @view_h * 100}%"}
            >
            </div>
          </div>
          <div :if={@show_row_counts} class="pointer-events-none absolute inset-0 z-20">
            <span
              :for={{cy, level} <- @row_levels}
              data-guide-y={cy}
              class="absolute left-[1%] ml-1.5 -translate-y-full pb-1 text-[10px] leading-none text-base-content/60 tabular-nums"
              style={"top: #{(cy - @pan_y) / @view_h * 100}%"}
            >
              {level}
            </span>
          </div>
          <svg
            id="chain-map"
            viewBox={"#{@pan_x} #{@pan_y} #{@view_w} #{@view_h}"}
            preserveAspectRatio="xMidYMid meet"
            class="relative z-10 block size-full touch-none select-none"
            phx-hook="MapDrag"
            data-map-id={@map && @map.id}
            data-selected={@selected_system_id}
            data-locked={to_string(@map_locked)}
            data-node-w={@node_w}
            data-node-h={@node_h}
          >
            <g :if={Map.get(assigns, :show_jump_lines, true)} id="map-edges">
              <path
                :for={{conn, from, to} <- @drawn_connections}
                id={"connection-#{conn.id}"}
                d={edge_path(from, to, @map_layout)}
                fill="none"
                stroke-dasharray={edge_dash(conn)}
                stroke-width={edge_stroke(conn, from, to, Map.get(assigns, :line_weight, 2))}
                style={"--class-ink: #{edge_ink(conn, from, to)}"}
                class="class-ink-stroke"
              >
                <title>{edge_title(conn, from, to)}</title>
              </path>
            </g>
            <g :if={@favorite_edges != []} id="map-favorite-edges">
              <path
                :for={{leaf, parent, jumps} <- @favorite_edges}
                id={"favorite-edge-#{leaf.id}"}
                d={edge_path(parent, leaf, @map_layout)}
                fill="none"
                stroke-dasharray="2 4"
                stroke-width="1"
                style={"--class-ink: #{edge_stable_color()}"}
                class="class-ink-stroke opacity-70"
              >
                <title>{favorite_edge_title(leaf, parent, jumps)}</title>
              </path>
            </g>
            <g :if={@favorite_leaves != []} id="map-favorite-nodes">
              <g
                :for={leaf <- @favorite_leaves}
                id={"favorite-node-#{leaf.system.id}"}
                transform={"translate(#{leaf.system.x}, #{leaf.system.y})"}
                class="cursor-pointer"
                data-system-id={leaf.system.id}
                data-favorite="true"
                phx-click="select-solar-system"
                phx-value-solar={leaf.system.solar_system_id}
                phx-target={@myself}
              >
                <rect
                  width={@node_w}
                  height={@node_h}
                  rx={@node_radius}
                  stroke-dasharray="6 4"
                  style={"--class-ink: #{node_color(leaf.system)}"}
                  class={[
                    if(selected_system?(leaf.system, assigns),
                      do: "fill-primary/30 stroke-primary",
                      else: "fill-base-200 class-ink-stroke"
                    )
                  ]}
                  stroke-width="2"
                >
                  <title>{favorite_edge_title(leaf.system, leaf.parent, leaf.jumps)}</title>
                </rect>
                <text
                  x={node_star_x(@node_radius)}
                  y={node_star_y(@node_radius)}
                  class="fill-base-content/70 text-lg font-semibold"
                >
                  ★
                </text>
                <g transform={"translate(0, #{node_text_offset("jumps", @node_h)})"}>
                  <text
                    x={@node_w / 2}
                    y="18"
                    text-anchor="middle"
                    style={"--class-ink: #{node_color(leaf.system)}"}
                    class="class-ink-fill text-base font-semibold tracking-wide"
                  >
                    {node_class(leaf.system)}
                  </text>
                  <text
                    x={@node_w / 2}
                    y="41"
                    text-anchor="middle"
                    class="fill-base-content text-lg font-bold cursor-pointer hover:underline"
                  >
                    {node_label(leaf.system)}
                  </text>
                  <text
                    x={@node_w / 2}
                    y="61"
                    text-anchor="middle"
                    style={count_style(leaf.route_class)}
                    class={["text-sm", count_class(leaf.route_class)]}
                  >
                    {leaf.jumps}
                  </text>
                </g>
              </g>
            </g>
            <g id="map-nodes">
              <g
                :for={system <- @systems}
                id={"node-#{system.id}"}
                transform={"translate(#{system.x}, #{system.y})"}
                class="cursor-pointer"
                data-system-id={system.id}
                data-unknown={to_string(system.unknown)}
                data-ephemeral={to_string(system.id < 0)}
                data-collapsed={to_string(MapSet.member?(@collapsed_ids, system.id))}
                phx-click={node_click(system, @root_ids)}
                phx-value-id={system.id}
                phx-value-solar={system.solar_system_id}
                phx-target={@myself}
              >
                <g :if={badge = collapsed_badge(system.id, assigns)} transform="translate(4, -20)">
                  <rect
                    width={badge.width}
                    height="16"
                    rx="8"
                    stroke-width="1"
                    class="fill-base-300 stroke-base-content/40"
                  />
                  <path
                    d="M 6 4 L 10 8 L 6 12"
                    fill="none"
                    stroke-width="1.5"
                    class="stroke-base-content/70"
                  />
                  <text x="15" y="11.5" class="fill-base-content text-[10px] font-semibold">
                    {badge.label}
                  </text>
                  <title>{node_hint(badge.count)}</title>
                </g>
                <rect
                  width={@node_w}
                  height={@node_h}
                  rx={@node_radius}
                  stroke-dasharray={if MapSet.member?(@loop_hint_ids, system.id), do: "6 4"}
                  style={"--class-ink: #{node_color(system)}"}
                  class={[
                    if(selected_system?(system, assigns),
                      do: "fill-primary/30 stroke-primary",
                      else: "fill-base-200 class-ink-stroke"
                    ),
                    if(
                      Map.get(assigns, :show_line_glow, true) and
                        MapSet.member?(@loop_hint_ids, system.id),
                      do: "class-ink-glow"
                    )
                  ]}
                  stroke-width="2"
                />
                <.effect_icon
                  :if={effect = node_effect(system)}
                  effect={effect}
                  x={node_inset(@node_radius)}
                  y={node_inset(@node_radius)}
                />
                <g
                  :if={tip = occupant_tip(Map.get(@occupant_members, system.id, []), assigns)}
                  transform={"translate(#{tip.badge_x}, 0)"}
                  data-occupant-badge={system.id}
                >
                  <clipPath id={"occupant-clip-#{system.id}"}>
                    <rect x="-14" y="-14" width="28" height="28" rx="8" />
                  </clipPath>
                  <image
                    id={"map-badge-image-#{system.id}"}
                    href={occupant_badge(tip.members)}
                    x="-14"
                    y="-14"
                    width="28"
                    height="28"
                    preserveAspectRatio="xMidYMid slice"
                    clip-path={"url(#occupant-clip-#{system.id})"}
                    phx-hook="ImageFallback"
                    data-img-fallback={EveImages.unknown_character_portrait(64)}
                  />
                  <rect
                    x="-14"
                    y="-14"
                    width="28"
                    height="28"
                    rx="8"
                    class="fill-none stroke-primary"
                    stroke-width="2"
                  />
                </g>
                <g
                  :if={length(Map.get(@occupant_members, system.id, [])) > 1}
                  transform={"translate(#{@node_w - 2}, 12)"}
                >
                  <circle r="8" class="fill-primary" />
                  <text
                    y="3.5"
                    text-anchor="middle"
                    class="fill-primary-content text-[10px] font-bold"
                  >
                    {length(Map.get(@occupant_members, system.id, []))}
                  </text>
                </g>
                <g transform={
                    "translate(0, #{node_text_offset(Map.get(@footer_by_system, system.id), @node_h)})"
                  }>
                  <text
                    x={@node_w / 2}
                    y="18"
                    text-anchor="middle"
                    style={"--class-ink: #{node_color(system)}"}
                    class="class-ink-fill text-base font-semibold tracking-wide"
                  >
                    {node_class(system)}
                  </text>
                  <text
                    x={@node_w / 2}
                    y="41"
                    text-anchor="middle"
                    class="fill-base-content text-lg font-bold cursor-pointer hover:underline"
                    phx-click={node_signature_click(@signature_by_system, system.id, @root_ids)}
                    phx-value-id={system.id}
                    phx-target={@myself}
                  >
                    {node_label(system)}
                  </text>
                  <text
                    :if={footer = Map.get(@footer_by_system, system.id)}
                    x={@node_w / 2}
                    y="61"
                    text-anchor="middle"
                    class={footer_class(@root_ids, system.id)}
                    phx-click={footer_click(@root_ids, system.id)}
                    phx-value-id={system.id}
                    phx-value-sig={footer.id}
                    phx-target={@myself}
                  >
                    {footer.text}
                  </text>
                </g>
                <g :if={activity = node_activity(@stats, system.id)}>
                  <circle
                    :if={activity.jumps > 0}
                    cx={node_dot_x(@node_w, @node_radius)}
                    cy={@node_h}
                    r="4"
                    class="fill-info"
                  >
                    <title>{"#{activity.jumps} jumps"}</title>
                  </circle>
                  <circle
                    :if={activity.kills > 0}
                    cx={node_dot_x(@node_w, @node_radius) - 14}
                    cy={@node_h}
                    r="4"
                    class="fill-error"
                  >
                    <title>{"#{activity.kills} kills"}</title>
                  </circle>
                </g>
                <g
                  :for={{label, tip, x, y, color, text_color} <- node_badges(system, @node_radius)}
                  :if={Map.get(assigns, :show_node_badges, true)}
                  transform={"translate(#{x}, #{y})"}
                  style={"--badge-bg: #{color}; --badge-ink: #{text_color}"}
                >
                  <rect
                    width={badge_width(label)}
                    height="16"
                    rx="4"
                    stroke-width="0.5"
                    class="badge-swatch stroke-base-content/30"
                  />
                  <text
                    x={badge_width(label) / 2}
                    y="12"
                    text-anchor="middle"
                    class="badge-swatch-ink text-[10px] font-semibold"
                  >
                    {label}
                    <title>{tip}</title>
                  </text>
                </g>
              </g>
            </g>
          </svg>
          <svg
            id="occupant-tips"
            viewBox={"#{@pan_x} #{@pan_y} #{@view_w} #{@view_h}"}
            preserveAspectRatio="xMidYMid meet"
            class="pointer-events-none absolute inset-0 z-30 size-full"
          >
            <g
              :for={system <- @systems}
              :if={tip = occupant_tip(Map.get(@occupant_members, system.id, []), assigns)}
              id={"occupant-tip-#{system.id}"}
              data-occupant-tip-id={system.id}
              data-tip-node-x={system.x}
              data-tip-node-y={system.y}
              data-tip-node-w={@node_w}
              data-tip-node-h={@node_h}
              data-tip-w={tip.width}
              data-tip-h={tip.height}
              data-tip-badge-x={tip.badge_x}
              transform={"translate(#{system.x + tip.badge_x}, #{system.y})"}
              class="opacity-0 transition-opacity duration-150"
            >
              <foreignObject
                x={tip.x}
                y={tip.y}
                width={tip.width}
                height={tip.height}
                data-occupant-tip
              >
                <div
                  xmlns="http://www.w3.org/1999/xhtml"
                  class="space-y-1 rounded-box border border-base-content/20 bg-base-300 p-2 shadow-xl"
                >
                  <div
                    :for={occupant <- tip.members}
                    class="flex items-center gap-2"
                  >
                    <img
                      :if={occupant.ship_type_id}
                      id={"map-tip-ship-#{system.id}-#{occupant.eve_id}"}
                      src={EveImages.type_render(occupant.ship_type_id, 64)}
                      alt=""
                      class="size-7 shrink-0 rounded object-cover"
                      phx-hook="ImageFallback"
                      data-img-fallback={ship_fallback(occupant.ship_type_id)}
                    />
                    <.icon
                      :if={is_nil(occupant.ship_type_id)}
                      name="hero-cube"
                      class="size-7 shrink-0 rounded bg-base-200 p-1 opacity-50"
                    />
                    <img
                      id={"map-tip-portrait-#{system.id}-#{occupant.eve_id}"}
                      src={EveImages.character_portrait(occupant.eve_id, 64)}
                      alt=""
                      class="size-7 shrink-0 rounded border border-primary"
                      phx-hook="ImageFallback"
                      data-img-fallback={EveImages.unknown_character_portrait(64)}
                    />
                    <span class="min-w-0 truncate text-xs leading-tight">
                      <span class="font-semibold">{occupant.character_name}</span><span :if={
                        ship_label(occupant)
                      }>{" - " <> ship_label(occupant)}</span>
                    </span>
                  </div>
                </div>
              </foreignObject>
            </g>
          </svg>
        </div>
      </div>
    </div>
    """
  end

  defp wormhole_sigs(_data, nil), do: []

  defp wormhole_sigs(data, mask_id), do: Data.list_wormhole_signatures(data, mask_id)

  defp with_system_positions(connections, systems) do
    by_id = Map.new(systems, &{&1.id, &1})

    Enum.map(connections, fn {conn, from, to} ->
      {conn, Map.get(by_id, from.id, from), Map.get(by_id, to.id, to)}
    end)
  end

  defp selected_name(_systems, nil), do: nil

  defp selected_name(systems, id) do
    case Enum.find(systems, &(&1.id == id)) do
      %{name: name} -> name
      nil -> nil
    end
  end

  defp selected_system?(system, assigns) do
    system.id == Map.get(assigns, :selected_system_id) or
      (is_integer(system.solar_system_id) and
         system.solar_system_id == Map.get(assigns, :selected_solar_system_id))
  end

  defp favorite_edges(leaves) do
    Enum.map(leaves, &{&1.system, &1.parent, &1.jumps})
  end

  defp favorite_edge_title(_leaf, parent, jumps) do
    "#{jumps} from #{parent.name}"
  end

  defp count_class(nil), do: "fill-base-content"
  defp count_class(_route_class), do: "class-ink-fill"

  defp count_style(nil), do: nil

  defp count_style(route_class) do
    "--class-ink: #{Ztripwire.Systems.color(%{sys_class: route_class})}"
  end

  defp edge_stable_color, do: @edge_stable

  defp edge_ink(conn, _from, _to) do
    cond do
      Mapping.gate_connection?(conn) -> @edge_gate
      conn.time_status in ["critical", "<1h"] -> @edge_critical
      conn.mass_status == "critical" -> @edge_critical
      conn.mass_status == "destab" -> @edge_destab
      frigate_connection?(conn) -> @edge_frigate
      true -> @edge_stable
    end
  end

  defp edge_dash(conn) do
    cond do
      Mapping.gate_connection?(conn) -> "2 4"
      conn.time_status == "critical" -> "4"
      conn.time_status == "<1h" -> "2 2"
      true -> nil
    end
  end

  defp edge_path(from, to, layout) when layout in ["left", "right"] do
    if same_lane?(from.x, to.x) do
      vertical_edge_path(from, to)
    else
      horizontal_edge_path(from, to)
    end
  end

  defp edge_path(from, to, _layout) do
    if same_lane?(from.y, to.y) do
      horizontal_edge_path(from, to)
    else
      vertical_edge_path(from, to)
    end
  end

  defp same_lane?(a, b), do: abs(a - b) < 0.5

  defp vertical_edge_path(from, to) do
    {node_w, node_h} = Mapping.node_size()
    x1 = from.x + node_w / 2
    y1 = from.y + node_h / 2
    x2 = to.x + node_w / 2
    y2 = to.y + node_h / 2

    if x1 == x2 and y1 == y2 do
      "M #{x1} #{y1} C #{x1 - 40} #{y1 - 50}, #{x1 + 40} #{y1 - 50}, #{x1} #{y1}"
    else
      {top_x, top_y, bottom_x, bottom_y} =
        if y1 <= y2,
          do: {x1, from.y + node_h, x2, to.y},
          else: {x2, to.y + node_h, x1, from.y}

      if top_x == bottom_x do
        "M #{top_x} #{top_y} V #{bottom_y}"
      else
        "M #{top_x} #{top_y} V #{(top_y + bottom_y) / 2} H #{bottom_x} V #{bottom_y}"
      end
    end
  end

  defp horizontal_edge_path(from, to) do
    {node_w, node_h} = Mapping.node_size()
    x1 = from.x + node_w / 2
    y1 = from.y + node_h / 2
    x2 = to.x + node_w / 2
    y2 = to.y + node_h / 2

    if x1 == x2 and y1 == y2 do
      "M #{x1} #{y1} C #{x1 - 40} #{y1 - 50}, #{x1 + 40} #{y1 - 50}, #{x1} #{y1}"
    else
      {left_x, left_y, right_x, right_y} =
        if x1 <= x2,
          do: {from.x + node_w, y1, to.x, y2},
          else: {to.x + node_w, y2, from.x, y1}

      if left_y == right_y do
        "M #{left_x} #{left_y} H #{right_x}"
      else
        "M #{left_x} #{left_y} H #{(left_x + right_x) / 2} V #{right_y} H #{right_x}"
      end
    end
  end

  defp row_groups(systems) do
    {_node_w, node_h} = Mapping.node_size()
    systems |> Enum.group_by(&(&1.y + node_h / 2)) |> Enum.sort_by(&elem(&1, 0))
  end

  defp row_levels(groups, systems, map) do
    base = map && map.home_solar_system_id
    base_row = home_row_index(groups, systems, base)

    groups
    |> Enum.with_index(fn {cy, _members}, level ->
      {cy, if(is_nil(base_row), do: level, else: abs(level - base_row))}
    end)
  end

  defp home_row_index(groups, systems, solar) when is_integer(solar) do
    case Enum.find(systems, &(&1.solar_system_id == solar)) do
      %{y: y} ->
        {_node_w, node_h} = Mapping.node_size()
        row_y = y + node_h / 2
        Enum.find_index(groups, fn {cy, _members} -> cy == row_y end)

      _ ->
        nil
    end
  end

  defp home_row_index(_groups, _systems, _solar), do: nil

  defp node_click(%{id: id}, _root_ids) when id < 0, do: "select-solar-system"

  defp node_click(%{unknown: true} = system, root_ids) do
    if MapSet.member?(root_ids, system.id), do: nil, else: "open-node-signature"
  end

  defp node_click(_system, _root_ids), do: "select-system"

  defp node_class(system), do: Ztripwire.Systems.display_class(system)

  defp node_signature_click(signatures, system_id, root_ids) do
    if Map.get(signatures, system_id) && not MapSet.member?(root_ids, system_id),
      do: "open-node-signature"
  end

  defp footer_class(root_ids, system_id) do
    if MapSet.member?(root_ids, system_id),
      do: "fill-base-content/60 text-sm",
      else: "fill-base-content/60 text-sm cursor-pointer hover:underline"
  end

  defp footer_click(root_ids, system_id) do
    if MapSet.member?(root_ids, system_id), do: nil, else: "open-node-signature"
  end

  defp signature_footer(signature) do
    letters = signature_letters(signature.sig_id)

    case SigParser.saved_name(signature.type_name) do
      nil -> letters
      name -> "#{name} - #{letters}"
    end
  end

  defp signature_letters(sig_id) do
    sig_id |> to_string() |> String.upcase() |> String.slice(0, 3)
  end

  defp node_label(%{unknown: true}), do: ""
  defp node_label(system), do: system.alias || system.name

  defp node_color(system), do: Ztripwire.Systems.color(system)

  defp visible_connections(assigns) do
    connections = Map.get(assigns, :connections, [])
    ids = MapSet.new(Map.get(assigns, :systems, []), & &1.id)

    Enum.filter(connections, fn {_conn, from, to} ->
      MapSet.member?(ids, from.id) and MapSet.member?(ids, to.id)
    end)
  end

  defp chain_connections(assigns) do
    chain_connection_pairs(
      Map.get(assigns, :chain_systems, []),
      Map.get(assigns, :connections, [])
    )
  end

  defp chain_connection_pairs(systems, connections) do
    ids = MapSet.new(systems, & &1.id)

    Enum.filter(connections, fn {_conn, from, to} ->
      MapSet.member?(ids, from.id) and MapSet.member?(ids, to.id)
    end)
  end

  defp loop_hint_ids(connections, cycle) do
    connections
    |> Enum.filter(fn {conn, _from, _to} -> MapSet.member?(cycle, conn.id) end)
    |> Enum.flat_map(fn {_conn, from, to} -> [from.id, to.id] end)
    |> MapSet.new()
  end

  defp node_badges(system, radius) do
    {node_w, node_h} = Mapping.node_size()
    inset = node_inset(radius)

    system
    |> Ztripwire.Systems.system_statics()
    |> Enum.map(&static_badge/1)
    |> Enum.map_reduce({inset, 0}, fn {label, tip, width, color, text_color}, {x, row} ->
      {x, row} =
        if x > inset and x + width > node_w - inset, do: {inset, row + 1}, else: {x, row}

      y = node_h - 8 + row * 20
      {{label, tip, x, y, color, text_color}, {x + width + 4, row}}
    end)
    |> elem(0)
  end

  defp static_badge(code) do
    code = code |> to_string() |> String.upcase()

    case Wormholes.leads_to(code) do
      [class] ->
        {class, "Static #{code} to #{class}", badge_width(class),
         Ztripwire.Systems.badge_color(class), Ztripwire.Systems.badge_text_color(class)}

      [_ | _] = classes ->
        label = Enum.join(classes, "/")

        {label, "Static #{code} to #{label}", badge_width(label),
         Ztripwire.Systems.badge_color(nil), "#ffffff"}

      [] ->
        {code, "Static wormhole: #{code}", badge_width(code), Ztripwire.Systems.badge_color(code),
         Ztripwire.Systems.badge_text_color(code)}
    end
  end

  defp badge_width(label), do: String.length(label) * 6 + 14

  defp node_effect(system), do: Ztripwire.Systems.display_effect(system)

  defp signature_by_system(connections, wh_sigs) do
    by_system =
      Enum.reduce(connections, %{}, fn {conn, from, to} = pair, acc ->
        if Mapping.gate_connection?(conn) do
          acc
        else
          acc
          |> Map.put_new(from.id, pair)
          |> Map.put_new(to.id, pair)
        end
      end)

    Map.new(by_system, fn {system_id, {conn, _from, _to}} ->
      code = conn.hole_type |> to_string() |> String.upcase()

      signature =
        Enum.find(
          wh_sigs,
          &(&1.map_system_id == system_id and
              (SigParser.hole_code(&1.type_name) || "") == code)
        )

      {system_id, signature}
    end)
  end

  defp footer_signature_by_system(drawn, parents, own_signatures, wh_sigs) do
    footers =
      drawn
      |> child_edges(parents)
      |> Enum.sort_by(fn {conn, parent, child} ->
        {if(untyped_connection?(conn) and not paired_edge?(wh_sigs, parent.id, child.id),
           do: 1,
           else: 0
         ), conn.id}
      end)
      |> Enum.reduce({%{}, MapSet.new()}, fn {conn, parent, child}, {acc, used} ->
        case footer_signature(wh_sigs, parent.id, child.id, conn, used) do
          nil -> {acc, used}
          signature -> {Map.put_new(acc, child.id, signature), MapSet.put(used, signature.id)}
        end
      end)
      |> elem(0)

    seed_root_signatures(footers, parents, own_signatures)
  end

  defp child_edges(drawn, parents) do
    Enum.flat_map(drawn, fn {conn, from, to} ->
      cond do
        Mapping.gate_connection?(conn) ->
          []

        Map.get(parents, to.id) == from.id ->
          [{conn, from, to}]

        Map.get(parents, from.id) == to.id ->
          [{conn, to, from}]

        true ->
          []
      end
    end)
  end

  defp footer_signature(wh_sigs, parent_id, child_id, conn, used) do
    code = connection_code(conn)

    if code == "" do
      candidates =
        wh_sigs
        |> Enum.filter(fn signature ->
          signature.map_system_id == parent_id and
            SigParser.hole_code(signature.type_name) == nil and
            not MapSet.member?(used, signature.id)
        end)

      Enum.find(candidates, &(&1.sig_id in signature_ids(wh_sigs, child_id))) ||
        List.first(candidates)
    else
      Enum.find(wh_sigs, fn signature ->
        signature.map_system_id == parent_id and
          SigParser.hole_code(signature.type_name) == code
      end)
    end
  end

  defp paired_edge?(wh_sigs, parent_id, child_id) do
    child_sig_ids = signature_ids(wh_sigs, child_id)

    Enum.any?(wh_sigs, fn signature ->
      signature.map_system_id == parent_id and
        SigParser.hole_code(signature.type_name) == nil and
        MapSet.member?(child_sig_ids, signature.sig_id)
    end)
  end

  defp signature_ids(wh_sigs, system_id) do
    wh_sigs
    |> Enum.filter(&(&1.map_system_id == system_id))
    |> MapSet.new(& &1.sig_id)
  end

  defp untyped_connection?(conn), do: connection_code(conn) == ""

  defp connection_code(conn), do: conn.hole_type |> to_string() |> String.upcase()

  defp footer_entries(signatures, parents) do
    Map.new(signatures, fn {id, signature} ->
      text =
        if is_nil(Map.get(parents, id)),
          do: SigParser.saved_name(signature.type_name),
          else: signature_footer(signature)

      {id, %{text: text, id: signature.id}}
    end)
  end

  defp seed_root_signatures(footers, parents, own_signatures) do
    Enum.reduce(parents, footers, fn {id, parent}, acc ->
      signature = Map.get(own_signatures, id)

      if (is_nil(parent) and signature) && SigParser.saved_name(signature.type_name) do
        Map.put_new(acc, id, signature)
      else
        acc
      end
    end)
  end

  defp edge_stroke(conn, _from, _to, line_weight) do
    if Mapping.gate_connection?(conn) do
      1
    else
      factor = conn |> known_jump() |> mass_factor()
      max(1, round(line_weight * factor))
    end
  end

  defp frigate_connection?(conn) do
    case known_jump(conn) do
      jump when is_number(jump) -> jump <= 5_000_000
      _ -> false
    end
  end

  defp known_jump(%{hole_type: code}) when is_binary(code) and code != "",
    do: Wormholes.jump(code)

  defp known_jump(_conn), do: nil

  defp mass_factor(nil), do: 1.0
  defp mass_factor(jump) when jump <= 5_000_000, do: 0.6
  defp mass_factor(jump) when jump <= 62_000_000, do: 1.0
  defp mass_factor(jump) when jump <= 375_000_000, do: 1.3
  defp mass_factor(_jump), do: 1.7

  defp edge_title(conn, from, to) do
    cond do
      Mapping.gate_connection?(conn) -> gate_edge_title(conn)
      is_binary(conn.hole_type) and conn.hole_type != "" -> Wormholes.render(conn.hole_type)
      true -> likely_title(from, to)
    end
  end

  defp gate_edge_title(conn) do
    case conn.jumps || 1 do
      1 -> "Stargate · 1 jump"
      jumps -> "Stargate · #{jumps} jumps"
    end
  end

  defp likely_title(from, to) do
    class1 = Ztripwire.Systems.display_class(from)
    class2 = Ztripwire.Systems.display_class(to)
    size = Wormholes.likely_wormhole(class1, class2)

    "Likely #{size} wormhole (#{class1 || "?"} ➔ #{class2 || "?"})"
  end

  defp align_ephemeral_occupants(occupants, systems) do
    ids = MapSet.new(systems, & &1.id)

    by_solar =
      systems
      |> Enum.filter(&(is_integer(&1.solar_system_id) and &1.solar_system_id > 0))
      |> Map.new(&{&1.solar_system_id, &1.id})

    Enum.map(occupants, fn occupant ->
      if MapSet.member?(ids, occupant.system_id) do
        occupant
      else
        case Map.get(by_solar, occupant.solar_system_id) do
          nil -> occupant
          system_id -> %{occupant | system_id: system_id}
        end
      end
    end)
  end

  defp occupant_members(occupants) do
    occupants
    |> Enum.group_by(& &1.system_id)
    |> Map.new(fn {system_id, members} ->
      {system_id, Enum.sort_by(members, & &1.character_name)}
    end)
  end

  defp occupant_badge([occupant]), do: EveImages.character_portrait(occupant.eve_id, 64)
  defp occupant_badge(_members), do: EveImages.unknown_character_portrait(64)

  defp occupant_tip(members, assigns) do
    case members do
      [] ->
        nil

      members ->
        node_w = Map.get(assigns, :node_w)
        node_h = Map.get(assigns, :node_h)
        rows = length(members)
        width = tip_width(members)

        height =
          rows * @occupant_row_h + (rows - 1) * @occupant_row_gap + 2 * @occupant_tip_pad

        x = 14 - node_w
        y = node_h + 8

        %{
          members: members,
          x: x,
          y: y,
          width: width,
          height: height,
          badge_x: node_w - 14 - @occupant_badge_inset
        }
    end
  end

  defp tip_width(members) do
    longest = members |> Enum.map(&String.length(tip_row_label(&1))) |> Enum.max()

    (longest * @occupant_char_w + @occupant_tip_chrome)
    |> max(@occupant_tip_w)
    |> min(@occupant_tip_max_w)
    |> ceil()
  end

  defp tip_row_label(occupant) do
    case ship_label(occupant) do
      nil -> occupant.character_name
      ship -> "#{occupant.character_name} - #{ship}"
    end
  end

  defp ship_fallback(type_id) when is_integer(type_id) and type_id > 0,
    do: EveImages.type_icon(type_id, 64)

  defp ship_fallback(_type_id), do: nil

  defp ship_label(occupant) do
    present(occupant[:ship_type_name]) || custom_ship_name(occupant[:ship_name])
  end

  defp node_activity(stats, system_id) do
    case Map.get(stats, system_id) do
      nil ->
        nil

      stat ->
        jumps = stat.jumps || 0
        kills = stat.kills || 0

        if jumps > 0 or kills > 0 do
          %{jumps: jumps, kills: kills}
        else
          nil
        end
    end
  end
end
