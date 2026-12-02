defmodule Ztripwire.SyncServer do
  use GenServer

  import Ecto.Query, only: [from: 2]

  alias Ztripwire.{Accounts, ESI, Mapping, Masks, Repo}
  alias Ztripwire.Mapping.{MapSystem, SystemActivity, SystemStat}

  @corp_sync_interval 6 * 60 * 60 * 1000

  @activity_interval 60 * 60 * 1000

  @startup_prune_retry 10_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(opts) do
    corp_sync_interval = Keyword.get(opts, :corp_sync_interval, @corp_sync_interval)
    activity_interval = Keyword.get(opts, :activity_interval, @activity_interval)

    schedule(:corp_sync, corp_sync_interval)
    schedule(:activity, activity_interval)

    {:ok, %{corp_sync_interval: corp_sync_interval, activity_interval: activity_interval},
     {:continue, :startup_prune}}
  end

  @impl true
  def handle_continue(:startup_prune, state) do
    if Application.get_env(:ztripwire, __MODULE__, []) |> Keyword.get(:prune_on_start, true) do
      startup_prune()
    end

    {:noreply, state}
  end

  @impl true
  def handle_info(:retry_startup_prune, state) do
    if Application.get_env(:ztripwire, __MODULE__, []) |> Keyword.get(:prune_on_start, true) do
      startup_prune()
    end

    {:noreply, state}
  end

  @impl true
  def handle_info({:run, :corp_sync}, state) do
    run_corp_sync()
    schedule(:corp_sync, state.corp_sync_interval)
    {:noreply, state}
  end

  def handle_info({:run, :activity}, state) do
    sync_activity()
    schedule(:activity, state.activity_interval)
    {:noreply, state}
  end

  defp run_corp_sync do
    do_run_corp_sync()
  rescue
    e ->
      Ztripwire.Log.emit(:error, %{
        event: "corp_sync",
        outcome: "skipped",
        error: Ztripwire.Log.error_from(e)
      })

      :ok
  end

  defp do_run_corp_sync do
    started = System.monotonic_time(:millisecond)
    characters = Accounts.list_characters()

    {synced, failures} =
      characters
      |> Enum.chunk_every(10)
      |> Enum.with_index()
      |> Enum.reduce({0, []}, fn {chunk, index}, {synced, failures} ->
        if index > 0, do: Process.sleep(2_000)

        Enum.reduce(chunk, {synced, failures}, fn character, {synced, failures} ->
          case sync_character(character, source: :background) do
            {:error, reason} ->
              {synced, [failure(character, reason) | failures]}

            _result ->
              {synced + 1, failures}
          end
        end)
      end)

    pruned = safe_prune("corp_sync")

    Ztripwire.Log.info(%{
      event: "corp_sync",
      outcome: if(length(failures) == 0, do: "success", else: "error"),
      characters: length(characters),
      synced: synced,
      failed: length(failures),
      failures: failures |> Enum.reverse() |> Enum.take(10),
      pruned_masks: length(pruned),
      duration_ms: System.monotonic_time(:millisecond) - started
    })
  end

  def sync_character(%Ztripwire.Accounts.Character{} = character, opts \\ []) do
    esi_opts = Keyword.merge([refresh: true], opts)

    case ESI.get_character(character.eve_id, esi_opts) do
      {:ok, %{"corporation_id" => corporation_id} = body} ->
        corporation_name =
          case ESI.get_corporation(corporation_id, esi_opts) do
            {:ok, %{"name" => name}} -> name
            _ -> character.corporation_name
          end

        character
        |> Ecto.Changeset.change(%{
          corporation_id: corporation_id,
          corporation_name: corporation_name,
          alliance_id: body["alliance_id"]
        })
        |> Repo.update()

      {:error, reason} ->
        {:error, reason}
    end
  end

  def sync_activity do
    started = System.monotonic_time(:millisecond)
    pruned_flares = prune_flares()
    now = DateTime.utc_now() |> DateTime.truncate(:second)
    {jumps, jumps_error} = fetch(fn -> ESI.get_system_jumps(source: :background) end)
    {kills, kills_error} = fetch(fn -> ESI.get_system_kills(source: :background) end)

    apply_system_activity(jumps, :jumps, now)
    apply_system_activity(kills, :kills, now)
    record_activity_history(jumps, kills, now)
    _ = Mapping.prune_system_activity(DateTime.add(now, -8 * 86_400, :second))

    errors = Enum.reject([jumps_error, kills_error], &is_nil/1)

    fields = %{
      event: "activity_sync",
      outcome: if(errors == [], do: "success", else: "error"),
      jumps: length(jumps),
      kills: length(kills),
      pruned_flares: pruned_flares,
      errors: errors,
      duration_ms: System.monotonic_time(:millisecond) - started
    }

    Ztripwire.Log.emit(if(errors == [], do: :info, else: :error), fields)

    :ok
  end

  defp fetch(fun) do
    case fun.() do
      {:ok, rows} when is_list(rows) -> {rows, nil}
      {:error, reason} -> {[], Ztripwire.Log.error_from(reason)}
      other -> {[], Ztripwire.Log.error_from(other)}
    end
  end

  defp prune_flares do
    case Mapping.prune_expired_flares() do
      {:ok, count} when is_integer(count) -> count
      _result -> 0
    end
  end

  defp failure(character, reason) do
    %{
      eve_id: character.eve_id,
      name: character.name,
      error: Ztripwire.Log.error_from(reason)
    }
  end

  defp startup_prune do
    Masks.prune_orphan_masks()
    |> log_pruned_masks("startup")
  rescue
    e ->
      Ztripwire.Log.emit(:error, %{
        event: "masks_pruned",
        outcome: "deferred",
        context: "startup",
        error: Ztripwire.Log.error_from(e)
      })

      Process.send_after(self(), :retry_startup_prune, @startup_prune_retry)
      :ok
  end

  defp safe_prune(context) do
    Masks.prune_orphan_masks()
  rescue
    e ->
      Ztripwire.Log.emit(:error, %{
        event: "masks_pruned",
        outcome: "skipped",
        context: context,
        error: Ztripwire.Log.error_from(e)
      })

      []
  end

  defp log_pruned_masks([], _context), do: :ok

  defp log_pruned_masks(masks, context) do
    Ztripwire.Log.info(%{
      event: "masks_pruned",
      outcome: "success",
      context: context,
      count: length(masks),
      names: Enum.map(masks, & &1.name)
    })
  end

  defp record_activity_history(jumps, kills, now) do
    jumps_by_system =
      Map.new(jumps, fn row -> {esi_solar_id(row), row["ship_jumps"] || 0} end)

    kills_by_system =
      Map.new(kills, fn row ->
        {esi_solar_id(row),
         {row["ship_kills"] || 0, row["pod_kills"] || 0, row["npc_kills"] || 0}}
      end)

    rows =
      for solar_system_id <- Mapping.map_solar_ids() do
        {ship_kills, pod_kills, npc_kills} = Map.get(kills_by_system, solar_system_id, {0, 0, 0})

        %{
          solar_system_id: solar_system_id,
          recorded_at: now,
          ship_jumps: Map.get(jumps_by_system, solar_system_id, 0),
          ship_kills: ship_kills,
          pod_kills: pod_kills,
          npc_kills: npc_kills,
          inserted_at: now,
          updated_at: now
        }
      end

    rows
    |> Enum.chunk_every(500)
    |> Enum.each(&Repo.insert_all(SystemActivity, &1, on_conflict: :nothing))

    :ok
  end

  defp apply_system_activity(rows, field, now) when is_list(rows) do
    values =
      Enum.reduce(rows, %{}, fn row, acc ->
        case esi_solar_id(row) do
          nil ->
            acc

          solar_system_id ->
            Elixir.Map.put(
              acc,
              solar_system_id,
              row["ship_jumps"] || row["ship_kills"] || row["kills"] || 0
            )
        end
      end)

    if map_size(values) > 0 do
      systems =
        Repo.all(
          from(s in MapSystem,
            where: s.solar_system_id in ^Elixir.Map.keys(values),
            select: {s.id, s.solar_system_id}
          )
        )

      entries =
        Enum.map(systems, fn {id, solar_system_id} ->
          %{
            field => Elixir.Map.fetch!(values, solar_system_id),
            map_system_id: id,
            recorded_at: now,
            inserted_at: now,
            updated_at: now
          }
        end)

      Repo.insert_all(
        SystemStat,
        entries,
        Ztripwire.Repo.Upsert.conflict_options(
          {:replace, [field, :recorded_at, :updated_at]},
          :map_system_id
        )
      )
    end

    :ok
  end

  defp esi_solar_id(row), do: row["solar_system_id"] || row["system_id"]

  defp schedule(job, interval), do: Process.send_after(self(), {:run, job}, interval)
end
