defmodule Ztripwire.EVEScout do
  alias Ztripwire.{Mapping, Repo, Systems}
  alias Ztripwire.Mapping.Map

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

  def import(%Map{} = map, entries, character, opts \\ []) do
    result =
      Repo.transaction(fn ->
        if Keyword.get(opts, :replace, true), do: Mapping.clear_escout_links(map.mask_id)
        existing_systems = Mapping.list_systems(map.mask_id)

        case Mapping.ensure_chain_system(map, thera_attrs()) do
          {:ok, thera, _} ->
            imported =
              entries
              |> thera_links()
              |> Enum.reduce(0, fn entry, count ->
                case import_link(map, thera, entry, character) do
                  :ok -> count + 1
                  :skip -> count
                end
              end)

            anchor_thera(map, thera, existing_systems)
            %{thera: thera, imported: imported}

          {:error, reason} ->
            Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, summary} -> {:ok, summary}
      {:error, reason} -> {:error, reason}
    end
  end

  defp thera_attrs do
    Mapping.thera_solar_system_id()
    |> Systems.sde_attrs(Mapping.thera_name())
    |> Elixir.Map.merge(%{
      solar_system_id: Mapping.thera_solar_system_id(),
      name: Mapping.thera_name()
    })
  end

  defp anchor_thera(map, thera, existing_systems) do
    anchor =
      Enum.find(
        existing_systems,
        &(&1.id != thera.id and &1.solar_system_id == map.home_solar_system_id)
      )

    if anchor && Mapping.connection_between(map.mask_id, thera.id, anchor.id) == nil do
      Mapping.upsert_connection(map.mask_id, thera.id, anchor.id, %{source: "eve-scout"})
    end

    :ok
  end

  defp import_link(map, thera, entry, character) do
    {far_id, far_name, thera_sig, far_sig} = sides(entry)

    if is_integer(far_id) and far_id != thera.solar_system_id and is_binary(far_name) do
      attrs =
        %{solar_system_id: far_id, name: far_name}
        |> Elixir.Map.merge(Systems.sde_attrs(far_id, far_name))

      with {:ok, far, _} <- Mapping.ensure_chain_system(map, attrs) do
        case Mapping.connection_between(map.mask_id, thera.id, far.id) do
          nil -> link_imported_hole(map, thera, far, entry, thera_sig, far_sig, character)
          _existing -> :ok
        end
      else
        {:error, _} -> :skip
      end
    else
      :skip
    end
  end

  defp link_imported_hole(map, thera, far, entry, thera_sig, far_sig, character) do
    case Mapping.upsert_connection(map.mask_id, thera.id, far.id, %{
           hole_type: entry["wh_type"],
           time_status: time_status(entry["remaining_hours"]),
           mass_status: "stable",
           source: "eve-scout"
         }) do
      {:ok, _, _} ->
        ensure_signature(thera, thera_sig, entry, character)
        ensure_signature(far, far_sig, entry, character)
        :ok

      {:error, _} ->
        :skip
    end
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

  defp ensure_signature(system, sig_id, entry, character) do
    with true <- valid_sig_id?(sig_id),
         nil <- Mapping.get_signature_by_sig_id(system.id, sig_id) do
      attrs = %{
        sig_id: String.upcase(sig_id),
        kind: "signature",
        site_type: "wormhole",
        type_name: "EVE-Scout Wormhole (#{entry["wh_type"] || "????"})",
        life_length: life_length(entry["remaining_hours"]),
        expires_at: parse_time(entry["expires_at"]),
        inserted_at: parse_time(entry["created_at"]),
        source: "eve-scout"
      }

      _ = Mapping.create_signature(system, attrs, character)
      :ok
    else
      _ -> :skip
    end
  end

  defp valid_sig_id?(sig_id) when is_binary(sig_id),
    do: Regex.match?(~r/^[A-Za-z]{3}-\d{3}$/, String.trim(sig_id))

  defp valid_sig_id?(_), do: false

  defp life_length(hours) when is_number(hours) and hours > 0, do: round(hours * 3600)
  defp life_length(_), do: 1

  defp time_status(hours) when is_number(hours) and hours < 1, do: "<1h"
  defp time_status(hours) when is_number(hours) and hours < 4, do: "critical"
  defp time_status(_), do: "stable"

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, time, _offset} -> DateTime.to_naive(time)
      _ -> nil
    end
  end

  defp parse_time(_), do: nil
end
