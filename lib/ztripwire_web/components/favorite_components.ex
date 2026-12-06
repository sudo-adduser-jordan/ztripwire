defmodule ZtripwireWeb.FavoriteComponents do
  use Phoenix.Component

  use Phoenix.VerifiedRoutes,
    endpoint: ZtripwireWeb.Endpoint,
    router: ZtripwireWeb.Router,
    statics: ZtripwireWeb.static_paths()

  alias Ztripwire.Systems
  alias Ztripwire.Systems.Catalog

  attr :id, :string, required: true
  attr :systems, :list, default: []
  attr :favorite_ids, :any, default: []

  def favorite_menu(assigns) do
    assigns = assign(assigns, :favorites, favorites(assigns.systems, assigns.favorite_ids))

    ~H"""
    <div
      id={@id}
      class="dropdown-content z-10 max-h-64 w-48 max-w-[calc(100vw-1rem)] overflow-y-auto rounded bg-base-200 p-1 text-xs shadow"
    >
      <p :if={@favorites == []} class="px-2 py-1 opacity-60">
        No favorites yet
      </p>
      <a
        :for={fav <- @favorites}
        href={~p"/#{fav.name}"}
        title={"Select #{fav.name}"}
        class="flex w-full items-center gap-2 rounded px-2 py-1 text-left hover:bg-base-300"
      >
        <span
          class="inline-block size-2.5 shrink-0 rounded-full"
          style={"background-color: #{Systems.color(fav)}"}
        ></span>
        <span class="truncate font-mono">{fav.alias || fav.name}</span>
      </a>
    </div>
    """
  end

  defp favorites(systems, ids) do
    systems = List.wrap(systems)

    ids
    |> favorite_ids()
    |> Enum.map(&favorite_entry(systems, &1))
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq_by(& &1.solar_system_id)
    |> Enum.sort_by(&String.downcase(&1.name || ""))
  end

  defp favorite_ids(%MapSet{} = ids), do: ids
  defp favorite_ids(ids) when is_list(ids), do: MapSet.new(ids)
  defp favorite_ids(_ids), do: MapSet.new()

  defp favorite_entry(systems, solar_system_id) do
    Enum.find(systems, fn system ->
      system.solar_system_id == solar_system_id and not Map.get(system, :unknown, false)
    end) ||
      case Catalog.get(solar_system_id) do
        %{name: name, security: security} ->
          %{
            solar_system_id: solar_system_id,
            name: name,
            alias: nil,
            security: security
          }

        _ ->
          %{
            solar_system_id: solar_system_id,
            name: Systems.name_for(solar_system_id),
            alias: nil,
            security: nil
          }
      end
  end
end
