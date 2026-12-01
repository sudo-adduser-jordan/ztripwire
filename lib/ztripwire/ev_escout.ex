defmodule Ztripwire.EVEScout do
  alias Ztripwire.{Mapping, Systems}
  alias Ztripwire.Mapping.{MapConnection, MapSystem}

  @url "https://api.eve-scout.com/v2/public/signatures"
  @user_agent "Ztripwire/0.0.1 (+https://github.com/sudo-adduser-jordan/ztripwire)"

  def signatures(opts \\ []) do
    config = Application.get_env(:ztripwire, __MODULE__, [])

    if Keyword.get(config, :enabled, true) do
      url = Keyword.get(opts, :url, Keyword.get(config, :url, @url))

      req_opts =
        config
        |> Keyword.get(:req_options, [])
        |> Keyword.merge(Keyword.get(opts, :req_options, []))

      options =
        [
          headers: [{"user-agent", @user_agent}, {"accept", "application/json"}],
          receive_timeout: Keyword.get(opts, :timeout, 15_000)
        ]
        |> Keyword.merge(req_opts)

      case Req.get(url, options) do
        {:ok, %{status: 200, body: body}} when is_list(body) -> {:ok, body}
        {:ok, %{status: status, body: body}} -> {:error, {status, body}}
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, :disabled}
    end
  end

  def thera_links(entries) when is_list(entries) do
    thera = Mapping.thera_solar_system_id()

    Enum.filter(entries, fn entry ->
      entry["in_system_id"] == thera or entry["out_system_id"] == thera
    end)
  end

  def thera_links(_entries), do: []

  @doc """
  Builds the view-only Thera overlay.

  The overlay contains Thera and the real EVE-Scout links that land on a system
  already present on the chain. Nothing is written to the database, and no
  artificial home connection is created.
  """
  def overlay(entries, chain_systems) when is_list(entries) and is_list(chain_systems) do
    thera_solar = Mapping.thera_solar_system_id()
    by_solar = Map.new(chain_systems, &{&1.solar_system_id, &1})
    thera = Map.get(by_solar, thera_solar)

    {thera, systems, connections} =
      entries
      |> thera_links()
      |> Enum.reduce({thera, [], %{}}, fn entry, {thera, systems, connections} ->
        case sides(entry) do
          {far_id, _far_name, _thera_sig, _far_sig}
          when is_integer(far_id) and far_id != thera_solar ->
            case Map.get(by_solar, far_id) do
              %MapSystem{} = far ->
                thera = thera || thera_system()
                key = {thera.id, far.id}

                if Map.has_key?(connections, key) do
                  {thera, systems, connections}
                else
                  connection = connection(thera, far, entry)
                  {thera, ensure_system(systems, thera), Map.put(connections, key, connection)}
                end

              _ ->
                {thera, systems, connections}
            end

          _ ->
            {thera, systems, connections}
        end
      end)

    connections = connections |> Map.values() |> Enum.sort_by(& &1.id)

    if thera && connections != [] do
      systems =
        if Map.has_key?(by_solar, thera_solar) do
          []
        else
          ensure_system(systems, thera)
        end

      %{systems: systems, connections: connections}
    else
      %{systems: [], connections: []}
    end
  end

  def overlay(_entries, _chain_systems), do: %{systems: [], connections: []}

  defp thera_system do
    solar = Mapping.thera_solar_system_id()
    name = Mapping.thera_name()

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

    struct(MapSystem, attrs)
  end

  defp ensure_system(systems, %MapSystem{id: id} = system) do
    if Enum.any?(systems, &(&1.id == id)), do: systems, else: systems ++ [system]
  end

  defp connection(thera, far, entry) do
    %MapConnection{
      id: -far.solar_system_id,
      from_system_id: thera.id,
      to_system_id: far.id,
      hole_type: entry["wh_type"],
      time_status: time_status(entry["remaining_hours"]),
      mass_status: "stable",
      source: "eve-scout"
    }
  end

  defp sides(entry) do
    thera = Mapping.thera_solar_system_id()

    if entry["out_system_id"] == thera do
      {entry["in_system_id"], entry["in_system_name"], entry["out_signature"],
       entry["in_signature"]}
    else
      {entry["out_system_id"], entry["out_system_name"], entry["in_signature"],
       entry["out_signature"]}
    end
  end

  defp time_status(hours) when is_number(hours) and hours < 1, do: "<1h"
  defp time_status(hours) when is_number(hours) and hours < 4, do: "critical"
  defp time_status(_), do: "stable"
end
