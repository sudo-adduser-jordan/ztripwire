defmodule Ztripwire.RateLimit do
  use GenServer

  @table :ztripwire_rate_limit
  @sweep_interval 30_000
  @retention 600_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def hit(bucket, key, limit, window_ms)
      when is_integer(limit) and limit > 0 and is_integer(window_ms) and window_ms > 0 do
    now = System.monotonic_time(:millisecond)
    window_start = now - Integer.mod(now, window_ms)
    entry = {bucket, key, window_start}
    count = :ets.update_counter(@table, entry, {2, 1}, {entry, 0})

    if count > limit do
      {:error, window_ms - (now - window_start)}
    else
      {:ok, limit - count}
    end
  rescue
    ArgumentError ->
      report_unavailable(bucket)
      {:ok, limit}
  end

  def hit(bucket, _key, limit, _window_ms) do
    Ztripwire.Log.error(%{
      event: "rate_limit_invalid_args",
      bucket: bucket,
      limit: limit,
      outcome: "error"
    })

    {:error, 0}
  end

  defp report_unavailable(bucket) do
    now_ms = System.monotonic_time(:millisecond)
    last_ms = :persistent_term.get({__MODULE__, :unavailable_at}, 0)

    if now_ms - last_ms > @sweep_interval do
      :persistent_term.put({__MODULE__, :unavailable_at}, now_ms)
      :persistent_term.put({__MODULE__, :unavailable}, true)

      Ztripwire.Log.error(%{
        event: "rate_limit_unavailable",
        bucket: bucket,
        reason: "ets_table_missing",
        fail_open: true
      })
    end

    :ok
  end

  def reset do
    :ets.delete_all_objects(@table)
    :ok
  rescue
    ArgumentError -> :ok
  end

  @impl true
  def init(_opts) do
    table =
      :ets.new(@table, [
        :named_table,
        :public,
        :set,
        read_concurrency: true,
        write_concurrency: true
      ])

    schedule_sweep()
    {:ok, table}
  end

  @impl true
  def handle_info(:sweep, table) do
    cutoff = System.monotonic_time(:millisecond) - @retention

    :ets.select_delete(table, [
      {{{:"$1", :"$2", :"$3"}, :_}, [{:<, :"$3", cutoff}], [true]}
    ])

    schedule_sweep()
    {:noreply, table}
  end

  defp schedule_sweep do
    Process.send_after(self(), :sweep, @sweep_interval)
  end
end
