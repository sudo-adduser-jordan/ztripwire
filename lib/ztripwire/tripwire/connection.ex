defmodule Ztripwire.Tripwire.Connection do
  use GenServer

  alias Ztripwire.Tripwire.Client
  alias Ztripwire.Tripwire.Config
  alias Ztripwire.Tripwire.Store

  @registry Ztripwire.Tripwire.Registry
  @supervisor Ztripwire.Tripwire.ConnectionSupervisor

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: via(opts[:id]))
  end

  def child_spec(opts) do
    %{id: opts[:id], start: {__MODULE__, :start_link, [opts]}, restart: :temporary}
  end

  def start(opts) do
    DynamicSupervisor.start_child(@supervisor, {__MODULE__, opts})
  end

  def stop(id) do
    case whereis(id) do
      nil -> :ok
      pid -> DynamicSupervisor.terminate_child(@supervisor, pid)
    end
  end

  def status(id) do
    case Store.get(id, :status) do
      {:ok, status} -> status
      :error -> :unknown
    end
  end

  def snapshot(id) do
    case Store.get(id, :snapshot) do
      {:ok, snapshot} -> snapshot
      :error -> nil
    end
  end

  def masks(id) do
    case Store.get(id, :masks) do
      {:ok, masks} -> masks
      :error -> []
    end
  end

  def retry(id) do
    case whereis(id) do
      nil -> {:error, :not_found}
      pid -> GenServer.call(pid, :retry, 15_000)
    end
  end

  def topic(id), do: "tripwire:" <> to_string(id)

  defp whereis(id) do
    case Registry.lookup(@registry, id) do
      [{pid, _value}] -> pid
      [] -> nil
    end
  end

  defp via(id), do: {:via, Registry, {@registry, id}}

  @impl true
  def init(opts) do
    state = %{
      id: opts[:id],
      target: opts[:target],
      username: opts[:username],
      password: opts[:password],
      system_id: Keyword.get(opts, :system_id, 30_000_142),
      system_name: Keyword.get(opts, :system_name),
      read_only: Keyword.get(opts, :read_only, Config.read_only?()),
      session: Keyword.get(opts, :session),
      version: nil,
      cookies: %{},
      mask: nil,
      snapshot: nil,
      timer: nil
    }

    {:ok, state, {:continue, :connect}}
  end

  @impl true
  def handle_continue(:connect, state), do: {:noreply, connect(state)}

  @impl true
  def handle_call(:retry, _from, state) do
    cancel(state.timer)
    {:reply, :ok, connect(state)}
  end

  @impl true
  def handle_info(:poll, state) do
    cancel(state.timer)
    state = state |> Map.put(:timer, nil) |> poll(:refresh)
    {:noreply, schedule(state)}
  end

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    cancel(state.timer)
    :ok
  end

  defp connect(state) do
    started = System.monotonic_time(:millisecond)

    case state.session do
      nil -> login(state, started)
      session -> adopt(state, session, started)
    end
  end

  defp adopt(state, session, started) do
    state = %{
      state
      | session: nil,
        cookies: session.cookies,
        mask: session.mask
    }

    state
    |> store_session(session)
    |> load_masks()
    |> poll(:init)
    |> schedule()
    |> log_connect(started, :ok)
  end

  defp login(state, started) do
    version = probe(state.target)

    case Client.login(state.target, state.username, state.password) do
      {:ok, session} ->
        state = %{state | cookies: session.cookies, mask: session.mask, version: version}
        Store.put(state.id, :version, version)

        state
        |> store_session(session)
        |> load_masks()
        |> poll(:init)
        |> schedule()
        |> log_connect(started, :ok)

      {:error, reason} ->
        Store.put(state.id, :status, {:failed, reason})
        broadcast(state.id, {:tripwire_failed, reason})
        log_connect(state, started, reason)
        state
    end
  end

  defp store_session(state, session) do
    Store.put(state.id, :character, session.character)
    Store.put(state.id, :mask, session.mask)
    Store.put(state.id, :status, :connected)
    state
  end

  defp probe(target) do
    case Client.probe(target) do
      {:ok, %{version: version}} -> version
      {:error, _reason} -> nil
    end
  end

  defp load_masks(state) do
    session = %{target: state.target, cookies: state.cookies}

    case Client.masks(session) do
      {:ok, %{"masks" => masks} = body, cookies} when is_list(masks) ->
        Store.put(state.id, :masks, masks)
        Store.put(state.id, :mask_index, body["active"])
        %{state | cookies: cookies}

      {:ok, _body, cookies} ->
        %{state | cookies: cookies}

      {:error, _reason} ->
        state
    end
  end

  defp poll(state, mode) do
    started = System.monotonic_time(:millisecond)
    session = %{target: state.target, cookies: state.cookies}

    case Client.refresh(session, refresh_params(state, mode)) do
      {:ok, body, cookies} when is_map(body) ->
        Store.put(state.id, :snapshot, body)
        Store.put(state.id, :status, :connected)
        Store.put(state.id, :updated_at, DateTime.utc_now())
        broadcast(state.id, {:tripwire_updated, state.id})
        log_poll(state, started, mode, :ok, body)
        %{state | cookies: cookies, snapshot: body}

      {:ok, _body, cookies} ->
        %{state | cookies: cookies}

      {:error, :session_expired} ->
        Store.put(state.id, :status, :session_expired)
        broadcast(state.id, {:tripwire_session_expired, state.id})
        log_poll(state, started, mode, :session_expired, nil)
        state

      {:error, reason} ->
        Store.put(state.id, :status, {:error, reason})
        broadcast(state.id, {:tripwire_failed, reason})
        log_poll(state, started, mode, reason, nil)
        state
    end
  end

  defp refresh_params(state, :init) do
    %{
      mode: "init",
      systemID: state.system_id,
      systemName: state.system_name,
      instance: state.id,
      version: state.version
    }
  end

  defp refresh_params(state, :refresh) do
    snapshot = state.snapshot || %{}
    signatures = Map.get(snapshot, "signatures", %{})
    comments = Map.get(snapshot, "comments", [])

    %{
      mode: "refresh",
      systemID: state.system_id,
      systemName: state.system_name,
      instance: state.id,
      version: state.version,
      signatureCount: map_size(signatures),
      signatureTime: max_field(signatures, "modifiedTime"),
      commentCount: length(comments),
      commentTime: max_comment_time(comments)
    }
  end

  defp max_field(rows, field) do
    rows
    |> list_of_maps()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Map.get(&1, field))
    |> Enum.reject(&is_nil/1)
    |> Enum.max(fn -> nil end)
  end

  defp max_comment_time(comments) do
    comments
    |> List.wrap()
    |> Enum.filter(&is_map/1)
    |> Enum.map(&Map.get(&1, "modified"))
    |> Enum.reject(&is_nil/1)
    |> Enum.max(fn -> nil end)
  end

  defp list_of_maps(value) do
    if is_map(value), do: Map.values(value), else: List.wrap(value)
  end

  defp schedule(%{timer: timer} = state) when not is_nil(timer), do: state

  defp schedule(state) do
    if retryable?(state) do
      %{state | timer: Process.send_after(self(), :poll, Config.poll_ms())}
    else
      state
    end
  end

  defp retryable?(state) do
    case Store.get(state.id, :status) do
      {:ok, :connected} -> true
      {:ok, {:error, _reason}} -> true
      _status -> false
    end
  end

  defp cancel(nil), do: :ok

  defp cancel(timer) do
    Process.cancel_timer(timer)
    :ok
  end

  defp broadcast(id, message) do
    Phoenix.PubSub.broadcast(Ztripwire.PubSub, topic(id), message)
  end

  defp log_connect(state, started, result) do
    Ztripwire.Log.info(%{
      event: "tripwire_connect",
      instance: state.id,
      host: state.target.host,
      version: state.version,
      duration_ms: System.monotonic_time(:millisecond) - started,
      outcome: outcome(result)
    })

    state
  end

  defp log_poll(state, started, mode, result, body) do
    Ztripwire.Log.info(%{
      event: "tripwire_poll",
      instance: state.id,
      host: state.target.host,
      mode: to_string(mode),
      duration_ms: System.monotonic_time(:millisecond) - started,
      signatures: count(body, "signatures"),
      wormholes: count(body, "wormholes"),
      outcome: outcome(result)
    })

    state
  end

  defp count(%{} = body, key) do
    case Map.get(body, key) do
      value when is_map(value) -> map_size(value)
      value when is_list(value) -> length(value)
      _value -> nil
    end
  end

  defp count(_body, _key), do: nil

  defp outcome(:ok), do: "success"
  defp outcome(:session_expired), do: "session_expired"
  defp outcome(_reason), do: "error"
end
