defmodule ZtripwireWeb.SignaturesComponent do
  use ZtripwireWeb, :live_component

  alias Ztripwire.Mapping
  alias Ztripwire.Signatures, as: SigParser
  alias Ztripwire.Systems

  @columns [
    %{key: "status", label: ""},
    %{key: "id", label: "ID"},
    %{key: "type", label: "Type"},
    %{key: "age", label: "Age"},
    %{key: "name", label: "Name"},
    %{key: "life", label: "Life"},
    %{key: "mass", label: "Mass"}
  ]
  @column_keys Enum.map(@columns, & &1.key)
  @mobile_lead ~w(status name type life age)

  def update(assigns, socket) do
    signatures =
      case {Map.get(assigns, :signatures), Map.get(assigns, :selected_system_id)} do
        {sigs, _} when is_list(sigs) ->
          sigs

        {_, nil} ->
          []

        {_, system_id} ->
          if Map.get(assigns, :demo?), do: [], else: Mapping.list_signatures(system_id)
      end

    previous_system_id = Map.get(socket.assigns, :selected_system_id)

    {:ok,
     socket
     |> assign(assigns)
     |> assign(:signatures, signatures)
     |> assign(:wh_targets, wh_targets(signatures, Map.get(assigns, :connections, [])))
     |> assign(:automapper?, automapper?(assigns))
     |> assign_new(:automapper_available?, fn -> true end)
     |> assign_new(:sort, fn -> persisted_sort(assigns) end)
     |> assign_new(:column_order, fn -> persisted_columns(assigns) end)
     |> assign_new(:mobile_columns?, fn -> false end)
     |> assign_new(:selected_signature_ids, fn -> MapSet.new() end)
     |> reset_selection_on_system_change(
       previous_system_id,
       Map.get(assigns, :selected_system_id)
     )
     |> prune_selected_signatures(signatures)
     |> assign_new(:undo_available, fn -> false end)
     |> assign_new(:redo_available, fn -> false end)}
  end

  defp persisted_sort(assigns) do
    column = Map.get(assigns, :signature_sort_column)
    dir = Map.get(assigns, :signature_sort_dir)

    cond do
      column in @column_keys and dir == "desc" -> %{column: column, dir: :desc}
      column in @column_keys -> %{column: column, dir: :asc}
      true -> nil
    end
  end

  defp persisted_columns(assigns) do
    case Map.get(assigns, :signature_columns) do
      list when is_list(list) and list != [] -> normalize_order(list)
      _ -> @column_keys
    end
  end

  defp reset_selection_on_system_change(socket, system_id, system_id), do: socket

  defp reset_selection_on_system_change(socket, _previous, _current),
    do: assign(socket, :selected_signature_ids, MapSet.new())

  defp prune_selected_signatures(socket, signatures) do
    ids = MapSet.new(signatures, &to_string(&1.id))
    update(socket, :selected_signature_ids, &MapSet.intersection(&1, ids))
  end

  defp wh_targets(signatures, connections) do
    {targets, _used} =
      signatures
      |> Enum.filter(&(&1.site_type == "wormhole"))
      |> Enum.reduce({%{}, MapSet.new()}, fn sig, {targets, used} ->
        case resolve_wormhole_target(sig, connections, used) do
          nil -> {targets, used}
          {conn, system} -> {Map.put(targets, sig.id, {conn, system}), MapSet.put(used, conn.id)}
        end
      end)

    targets
  end

  defp resolve_wormhole_target(sig, connections, used) do
    candidates =
      connections
      |> Enum.filter(fn {conn, from, to} ->
        not MapSet.member?(used, conn.id) and from.id != to.id and
          (from.id == sig.map_system_id or to.id == sig.map_system_id)
      end)
      |> Enum.reject(fn {conn, _from, _to} -> Mapping.gate_connection?(conn) end)

    code = SigParser.hole_code(sig.type_name)

    conn =
      cond do
        is_binary(code) and code != "????" ->
          Enum.find(candidates, fn {conn, _from, _to} ->
            SigParser.wormhole_code(conn.hole_type) == code
          end)

        code == "????" ->
          Enum.find(candidates, fn {conn, _from, _to} ->
            SigParser.hole_code(conn.hole_type) == "????"
          end) || untyped_connection(candidates)

        true ->
          known_peer_untyped_connection(candidates) || untyped_connection(candidates)
      end

    case conn do
      nil -> nil
      {conn, from, to} -> {conn, if(from.id == sig.map_system_id, do: to, else: from)}
    end
  end

  defp untyped_connection(candidates) do
    Enum.find(candidates, fn {conn, _from, _to} -> SigParser.hole_code(conn.hole_type) == nil end)
  end

  defp known_peer_untyped_connection(candidates) do
    Enum.find(candidates, fn {conn, from, to} ->
      SigParser.hole_code(conn.hole_type) == nil and not from.unknown and not to.unknown
    end)
  end

  defp mass_for(%{site_type: "wormhole"} = sig, wh_targets) do
    case Map.get(wh_targets, sig.id) do
      nil -> nil
      {conn, _system} -> conn.mass_status || "stable"
    end
  end

  defp mass_for(_sig, _wh_targets), do: nil

  defp mass_label(nil), do: "-"
  defp mass_label("stable"), do: "Stable"
  defp mass_label("destab"), do: "Destab"
  defp mass_label("critical"), do: "Critical"
  defp mass_label(other), do: to_string(other)

  defp mass_text_class("stable"), do: "text-success"
  defp mass_text_class("destab"), do: "text-warning"
  defp mass_text_class("critical"), do: "text-error"
  defp mass_text_class(_), do: "opacity-40"

  defp dest_name(system), do: system.alias || system.name

  def handle_event("toggle-automapper", _params, socket) do
    if socket.assigns[:automapper_available?] == false do
      {:noreply, socket}
    else
      send(self(), :toggle_automapper)
      {:noreply, assign(socket, :automapper?, !socket.assigns.automapper?)}
    end
  end

  def handle_event("sort", %{"column" => column}, socket) when column in @column_keys do
    sort =
      case socket.assigns.sort do
        %{column: ^column, dir: :asc} -> %{column: column, dir: :desc}
        _ -> %{column: column, dir: :asc}
      end

    send(self(), {:signature_sort, sort})
    {:noreply, assign(socket, :sort, sort)}
  end

  def handle_event("reorder-columns", %{"order" => order}, socket) when is_list(order) do
    order = normalize_order(order)
    send(self(), {:signature_columns, order})
    {:noreply, assign(socket, :column_order, order)}
  end

  def handle_event("mobile-columns", %{"mobile" => mobile}, socket) do
    {:noreply, assign(socket, :mobile_columns?, mobile)}
  end

  def handle_event("select-signature", %{"id" => id} = params, socket) do
    id = to_string(id)

    selected =
      if params["ctrlKey"] == true or params["metaKey"] == true do
        toggle_selected(socket.assigns.selected_signature_ids, id)
      else
        MapSet.new([id])
      end

    {:noreply, assign(socket, :selected_signature_ids, selected)}
  end

  def handle_event("select-all", _params, socket) do
    ids = MapSet.new(socket.assigns.signatures, &to_string(&1.id))
    {:noreply, assign(socket, :selected_signature_ids, ids)}
  end

  def handle_event("copy-selected", _params, socket) do
    signatures = selected_signatures(socket)

    if signatures == [] do
      {:noreply, socket}
    else
      text = Enum.map_join(signatures, "\r\n", &clipboard_row(&1, socket.assigns))
      {:noreply, push_event(socket, "clipboard-write", %{text: text})}
    end
  end

  def handle_event("delete-selected", _params, socket) do
    ids = MapSet.to_list(socket.assigns.selected_signature_ids)

    if ids == [] do
      {:noreply, socket}
    else
      send(self(), {:delete_selected, ids})
      {:noreply, assign(socket, :selected_signature_ids, MapSet.new())}
    end
  end

  def handle_event("delete-signature", %{"id" => id}, socket) do
    id = to_string(id)
    selected = socket.assigns.selected_signature_ids

    ids =
      if MapSet.size(selected) > 1 and MapSet.member?(selected, id),
        do: MapSet.to_list(selected),
        else: [id]

    send(self(), {:delete_selected, ids})
    {:noreply, assign(socket, :selected_signature_ids, MapSet.new())}
  end

  defp selected_signatures(socket) do
    selected = socket.assigns.selected_signature_ids

    socket.assigns.signatures
    |> Enum.filter(&MapSet.member?(selected, to_string(&1.id)))
    |> sort_signatures(socket.assigns.sort, socket.assigns.wh_targets)
  end

  defp clipboard_row(sig, assigns) do
    [
      signature_id_label(sig) || "",
      site_label(sig),
      sig.type_name || "",
      life_label(life_status(sig)),
      mass_label(mass_for(sig, assigns.wh_targets))
    ]
    |> Enum.join("\t")
  end

  defp toggle_selected(selected, id) do
    if MapSet.member?(selected, id) do
      MapSet.delete(selected, id)
    else
      MapSet.put(selected, id)
    end
  end

  attr :position, :map, default: %{"x" => 0, "y" => 6, "w" => 12, "h" => 6}

  def render(assigns) do
    ~H"""
    <div
      id={@id}
      class="grid-stack-item"
      gs-w={@position["w"]}
      gs-h={@position["h"]}
      gs-x={@position["x"]}
      gs-y={@position["y"]}
      tabindex="0"
      phx-hook="GridWidget"
    >
      <div class="grid-stack-item-content bg-base-100 flex min-h-0 flex-col overflow-hidden">
        <div class="shrink-0">
          <ul class="list rounded-box shadow-md">
            <li class="widget-header">
              <button
                class="btn btn-ghost btn-xs"
                title="Add signature"
                phx-click="open-add"
              >
                <.icon name="hero-plus" class="size-4" />
              </button>
              <button
                class="btn btn-ghost btn-xs"
                title="Undo"
                phx-click="undo"
                disabled={!@undo_available}
              >
                <.icon name="hero-arrow-uturn-left" class="size-4" />
              </button>
              <button
                class="btn btn-ghost btn-xs"
                title="Redo"
                phx-click="redo"
                disabled={!@redo_available}
              >
                <.icon name="hero-arrow-uturn-right" class="size-4" />
              </button>
              <button
                id="copy-selected-signatures"
                class="btn btn-ghost btn-xs"
                title="Copy selected signatures"
                phx-click="copy-selected"
                phx-target={@myself}
                disabled={MapSet.size(@selected_signature_ids) == 0}
              >
                <.icon name="hero-clipboard" class="size-4" />
              </button>
              <span class="ml-auto flex items-center gap-1">
                <span class="hidden text-xs tabular-nums opacity-60 sm:inline">
                  {length(@signatures)} signatures
                </span>
                <button
                  id="toggle-automapper"
                  class={[
                    "btn btn-ghost btn-xs",
                    @automapper_available? && @automapper? && "btn-primary"
                  ]}
                  disabled={!@automapper_available?}
                  title={
                    cond do
                      !@automapper_available? ->
                        "Select a character to track before enabling auto-mapper"

                      @automapper? ->
                        "Auto-mapper on for tracked characters"

                      true ->
                        "Auto-mapper off: only track presence"
                    end
                  }
                  phx-click="toggle-automapper"
                  phx-target={@myself}
                >
                  <span class={[
                    "flex size-4 items-center justify-center rounded-sm border text-[10px] font-bold leading-none",
                    if(@automapper_available? && @automapper?,
                      do: "border-primary bg-primary text-primary-content",
                      else: "border-current"
                    )
                  ]}>
                    A
                  </span>
                </button>
                <span
                  :if={@selected_system_name}
                  class="badge badge-primary badge-sm"
                >
                  {@selected_system_name}
                </span>
                <span
                  :if={!@selected_system_name}
                  class="text-xs opacity-60"
                >
                  {system_label(@selected_system_id)}
                </span>
              </span>
            </li>
          </ul>
        </div>
        <div
          id="signatures-scroll"
          class="signatures-scroll min-h-0 w-full max-w-full flex-1 overflow-auto"
          role="region"
          aria-label="Signatures"
          tabindex="0"
          phx-hook="ResponsiveColumns"
          phx-target={@myself}
        >
          <table
            id="signatures-table"
            class="widget-table table table-xs w-full"
            phx-hook="SignatureSelect"
            phx-target={@myself}
          >
            <caption class="sr-only">Signatures table</caption>
            <thead
              id="signature-columns"
              phx-hook="ColumnReorder"
              phx-target={@myself}
              class="sticky top-0 z-10 bg-base-200 backdrop-blur"
            >
              <tr>
                <th
                  :for={
                    col <- ordered_columns(displayed_column_order(@column_order, @mobile_columns?))
                  }
                  :key={col.key}
                  data-column={col.key}
                  draggable="true"
                  aria-sort={sort_aria(@sort, col.key)}
                  class="cursor-grab p-1 text-center text-xs active:cursor-grabbing"
                >
                  <button
                    type="button"
                    class="group inline-flex w-full cursor-grab items-center justify-center gap-0.5 rounded px-1 py-0.5 hover:bg-base-200 active:cursor-grabbing"
                    title={sort_title(col)}
                    phx-click="sort"
                    phx-value-column={col.key}
                    phx-target={@myself}
                  >
                    <span :if={col.label != ""}>{col.label}</span>
                    <span :if={col.label == ""} class="sr-only">Scan status</span>
                    <.icon
                      :if={sort_column?(@sort, col.key)}
                      name={sort_icon(@sort)}
                      class="size-3 opacity-80"
                    />
                    <.icon
                      :if={!sort_column?(@sort, col.key)}
                      name="hero-chevron-up-down"
                      class="size-3 opacity-0 transition-opacity group-hover:opacity-40"
                    />
                  </button>
                </th>
                <th class="p-1 text-center text-xs">
                  <span class="sr-only">Actions</span>
                </th>
              </tr>
            </thead>
            <tbody class="text-center">
              <tr
                :for={sig <- sort_signatures(@signatures, @sort, @wh_targets)}
                id={"signature-#{sig.id}"}
                data-signature-id={sig.id}
                data-selected={to_string(selected_signature?(@selected_signature_ids, sig))}
                phx-click="select-signature"
                phx-value-id={sig.id}
                phx-target={@myself}
                class={[
                  "cursor-pointer transition-colors",
                  if(selected_signature?(@selected_signature_ids, sig),
                    do: "bg-base-200",
                    else: "hover:bg-base-200"
                  )
                ]}
              >
                <td
                  :for={
                    col <- ordered_columns(displayed_column_order(@column_order, @mobile_columns?))
                  }
                  :key={col.key}
                  data-column={col.key}
                  class={["text-center", column_class(col.key)]}
                >
                  <.signature_cell
                    column={col.key}
                    sig={sig}
                    wh_targets={@wh_targets}
                  />
                </td>
                <td class="text-center">
                  <button
                    class="btn btn-ghost btn-xs"
                    title="Edit signature"
                    phx-click="open-edit"
                    phx-value-id={sig.id}
                  >
                    <.icon name="hero-pencil" class="size-4" />
                  </button>
                  <button
                    class="btn btn-ghost btn-xs"
                    title={delete_title(@selected_signature_ids, sig)}
                    phx-click="delete-signature"
                    phx-value-id={sig.id}
                    phx-target={@myself}
                    data-confirm={delete_confirm(@selected_signature_ids, sig)}
                  >
                    <.icon name="hero-trash" class="size-4" />
                  </button>
                </td>
              </tr>
              <tr :if={@signatures == []}>
                <td colspan={length(@column_order) + 1} class="py-4 text-center text-sm opacity-50">
                  No signatures yet. Click Add or paste scan results anywhere.
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </div>
    </div>
    """
  end

  attr :column, :string, required: true
  attr :sig, :any, required: true
  attr :wh_targets, :map, required: true

  defp signature_cell(%{column: "status"} = assigns) do
    ~H"""
    <.icon name={scan_icon(@sig)} class={["size-4", scan_icon_class(@sig)]} />
    """
  end

  defp signature_cell(%{column: "id"} = assigns) do
    ~H"""
    <button
      class="font-mono link link-hover"
      title="Edit signature"
      phx-click="open-edit"
      phx-value-id={@sig.id}
    >
      {signature_id_label(@sig)}
    </button>
    """
  end

  defp signature_cell(%{column: "type"} = assigns) do
    ~H"""
    <span class={["badge badge-xs", site_badge(@sig)]}>{site_label(@sig)}</span>
    """
  end

  defp signature_cell(%{column: "name"} = assigns) do
    ~H"""
    <span
      :if={@sig.site_type == "wormhole"}
      class="inline-flex items-center justify-center gap-1.5"
      title={@sig.type_name}
    >
      <span
        class="inline-block size-2 shrink-0 rounded-full"
        style={
          "background-color: #{Systems.color(wormhole_target(@sig, @wh_targets))}"
        }
      ></span>
      <.effect_icon
        :if={effect = Systems.display_effect(wormhole_target(@sig, @wh_targets))}
        effect={effect}
        size={14}
        class="shrink-0"
      />
      {wormhole_label(@sig, @wh_targets) || "-"}
    </span>
    <a
      :if={@sig.site_type != "wormhole" and sig_link(@sig)}
      href={sig_link(@sig)}
      target="_blank"
      rel="noopener noreferrer"
      class="link link-hover text-site-link"
    >
      {@sig.type_name}
    </a>
    <span :if={@sig.site_type != "wormhole" and is_nil(sig_link(@sig))}>
      {@sig.type_name || "-"}
    </span>
    """
  end

  defp signature_cell(%{column: "mass"} = assigns) do
    ~H"""
    <span class={["text-xs", mass_text_class(mass_for(@sig, @wh_targets))]}>
      {mass_label(mass_for(@sig, @wh_targets))}
    </span>
    """
  end

  defp signature_cell(%{column: "age"} = assigns) do
    ~H"""
    <span class="tabular-nums text-xs opacity-60">{format_age(@sig)}</span>
    """
  end

  defp signature_cell(%{column: "life"} = assigns) do
    ~H"""
    <span
      class={["text-xs", life_text_class(life_status(@sig))]}
      title={life_title(@sig)}
    >
      {life_label(life_status(@sig))}
    </span>
    """
  end

  defp signature_id_label(%{site_type: "gate"}), do: "Gate"
  defp signature_id_label(sig), do: sig.sig_id

  defp displayed_column_order(order, false), do: order

  defp displayed_column_order(order, true),
    do: @mobile_lead ++ Enum.reject(order, &(&1 in @mobile_lead))

  defp ordered_columns(order) do
    by_key = Map.new(@columns, &{&1.key, &1})
    ordered = Enum.flat_map(order, fn key -> List.wrap(Map.get(by_key, key)) end)
    ordered ++ Enum.reject(@columns, &(&1.key in order))
  end

  defp normalize_order(order) do
    known =
      order
      |> Enum.map(&to_string/1)
      |> Enum.filter(&(&1 in @column_keys))
      |> Enum.uniq()

    known ++ Enum.reject(@column_keys, &(&1 in known))
  end

  defp column_class("name"), do: "cell-truncate"
  defp column_class(_), do: nil

  defp selected_signature?(selected_ids, sig),
    do: MapSet.member?(selected_ids, to_string(sig.id))

  defp bulk_delete?(selected_ids, sig) do
    MapSet.size(selected_ids) > 1 and selected_signature?(selected_ids, sig)
  end

  defp delete_title(selected_ids, sig) do
    if bulk_delete?(selected_ids, sig), do: "Delete selected signatures", else: "Delete signature"
  end

  defp delete_confirm(selected_ids, sig) do
    if bulk_delete?(selected_ids, sig),
      do: "Delete selected signatures?",
      else: "Delete this signature?"
  end

  defp sort_title(%{label: ""}), do: "Click to sort by scan status · drag to reorder"
  defp sort_title(%{label: label}), do: "Click to sort by #{label} · drag to reorder"

  defp sort_column?(%{column: column}, column), do: true
  defp sort_column?(_sort, _column), do: false

  defp sort_icon(%{dir: :desc}), do: "hero-arrow-down"
  defp sort_icon(_sort), do: "hero-arrow-up"

  defp sort_aria(%{column: column, dir: :asc}, column), do: "ascending"
  defp sort_aria(%{column: column, dir: :desc}, column), do: "descending"
  defp sort_aria(_sort, _column), do: nil

  defp sort_signatures(signatures, nil, _wh_targets), do: signatures

  defp sort_signatures(signatures, %{column: column, dir: dir}, wh_targets) do
    Enum.sort_by(signatures, &sort_key(&1, column, wh_targets), dir)
  end

  defp sort_key(sig, "status", _wh_targets),
    do: {scan_rank(sig), signature_id_label(sig)}

  defp sort_key(sig, "id", _wh_targets),
    do: String.downcase(signature_id_label(sig) || "")

  defp sort_key(sig, "type", _wh_targets), do: String.downcase(site_label(sig))

  defp sort_key(sig, "name", wh_targets) do
    case wormhole_label(sig, wh_targets) || sig.type_name do
      nil -> {1, ""}
      name -> {0, String.downcase(name)}
    end
  end

  defp sort_key(sig, "mass", wh_targets), do: mass_rank(mass_for(sig, wh_targets))
  defp sort_key(sig, "age", _wh_targets), do: age_seconds(sig)

  defp sort_key(%{site_type: "gate"}, "life", _wh_targets), do: 9_999_999_999

  defp sort_key(sig, "life", _wh_targets), do: life_seconds(sig)

  defp scan_rank(%{site_type: type}) when type in ~w(combat data relic ore gas wormhole gate),
    do: 0

  defp scan_rank(_sig), do: 1

  defp mass_rank(nil), do: 3
  defp mass_rank("stable"), do: 0
  defp mass_rank("destab"), do: 1
  defp mass_rank("critical"), do: 2
  defp mass_rank(_mass), do: 3

  defp system_label(nil), do: "no system selected"
  defp system_label(_), do: "system selected"

  defp automapper?(assigns) do
    case Map.get(assigns, :automapper?) do
      nil ->
        case Map.get(assigns, :character) do
          %{} = character -> Map.get(character, :automapper) != false
          _ -> false
        end

      automapper? ->
        automapper?
    end
  end

  defp sig_link(%{type_name: name}), do: SigParser.external_link(name)
  defp sig_link(_), do: nil

  defp wormhole_label(%{site_type: "wormhole"} = sig, wh_targets) do
    case wormhole_target(sig, wh_targets) do
      nil -> wormhole_display(sig)
      system -> dest_label(system)
    end
  end

  defp wormhole_label(sig, _wh_targets), do: sig.type_name

  defp dest_label(system) do
    case Systems.display_class(system) do
      nil -> dest_name(system)
      class -> "#{dest_name(system)} (#{class})"
    end
  end

  defp wormhole_target(%{site_type: "wormhole"} = sig, wh_targets) do
    case Map.get(wh_targets, sig.id) do
      nil -> nil
      {_conn, system} -> system
    end
  end

  defp wormhole_target(_sig, _wh_targets), do: nil

  defp wormhole_display(%{site_type: "wormhole", type_name: name})
       when is_binary(name) do
    case String.trim(name) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp wormhole_display(_), do: nil

  defp kind_label(%{kind: "anomaly"}), do: "Anomaly"
  defp kind_label(_), do: "Signature"

  defp site_label(%{site_type: type}) when type in ~w(combat data relic ore gas wormhole gate),
    do: String.capitalize(type)

  defp site_label(sig), do: kind_label(sig)

  defp site_badge(%{site_type: "wormhole"}), do: "badge-info"
  defp site_badge(%{site_type: "combat"}), do: "badge-error"
  defp site_badge(%{site_type: "data"}), do: "badge-warning"
  defp site_badge(%{site_type: "relic"}), do: "badge-secondary"
  defp site_badge(%{site_type: "ore"}), do: "badge-accent"
  defp site_badge(%{site_type: "gas"}), do: "badge-success"
  defp site_badge(%{site_type: "gate"}), do: "badge-primary"
  defp site_badge(%{kind: "anomaly"}), do: "badge-neutral"
  defp site_badge(_), do: "badge-ghost"

  defp scan_icon(%{site_type: type}) when type in ~w(combat data relic ore gas wormhole gate),
    do: "hero-check"

  defp scan_icon(_), do: "hero-x-mark"

  defp scan_icon_class(%{site_type: type})
       when type in ~w(combat data relic ore gas wormhole gate),
       do: "text-success"

  defp scan_icon_class(_), do: "text-error"

  defp life_seconds(%{site_type: "gate"}), do: :infinity

  defp life_seconds(%{expires_at: %DateTime{} = expires_at}) do
    max(DateTime.diff(expires_at, DateTime.utc_now(), :second), 0)
  end

  defp life_seconds(%{expires_at: %NaiveDateTime{} = expires_at}) do
    max(NaiveDateTime.diff(expires_at, NaiveDateTime.utc_now(), :second), 0)
  end

  defp life_seconds(%{inserted_at: inserted_at, life_length: life_length}) do
    inserted_at
    |> DateTime.from_naive!("Etc/UTC")
    |> SigParser.life_left(life_length || SigParser.default_life_length())
  end

  defp age_seconds(%{inserted_at: inserted_at}) do
    inserted_at
    |> DateTime.from_naive!("Etc/UTC")
    |> SigParser.age_seconds()
  end

  defp format_life_left(sig) do
    seconds = life_seconds(sig)

    hours = div(seconds, 3600)
    minutes = rem(seconds, 3600) |> div(60)
    "#{hours}h #{String.pad_leading(Integer.to_string(minutes), 2, "0")}m"
  end

  defp life_title(%{site_type: "gate"}), do: "Does not expire"
  defp life_title(sig), do: "Expires in " <> format_life_left(sig)

  defp life_status(%{site_type: "gate"}), do: :permanent
  defp life_status(sig), do: sig |> life_seconds() |> SigParser.life_status()

  defp life_label(:stable), do: "Stable"
  defp life_label(:eol), do: "EOL"
  defp life_label(:critical), do: "Critical"
  defp life_label(:expired), do: "Expired"
  defp life_label(:permanent), do: "Permanent"

  defp life_text_class(:stable), do: "text-success"
  defp life_text_class(:eol), do: "text-warning"
  defp life_text_class(:critical), do: "text-error"
  defp life_text_class(:expired), do: "text-error"
  defp life_text_class(:permanent), do: "opacity-60"

  defp format_age(sig) do
    sig |> age_seconds() |> format_duration()
  end

  defp format_duration(seconds) when seconds < 60, do: "<1m"
  defp format_duration(seconds) when seconds < 3600, do: "#{div(seconds, 60)}m"

  defp format_duration(seconds) when seconds < 86_400 do
    hours = div(seconds, 3600)
    minutes = rem(seconds, 3600) |> div(60) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{hours}h #{minutes}m"
  end

  defp format_duration(seconds) do
    days = div(seconds, 86_400)
    hours = rem(seconds, 86_400) |> div(3600)
    "#{days}d #{hours}h"
  end
end
