defmodule ZtripwireWeb.Plugs.WideEvent do
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    start = System.monotonic_time(:millisecond)
    request_id = request_id(conn)

    event =
      Ztripwire.Log.new(%{
        request_id: request_id,
        method: conn.method,
        path: conn.request_path,
        remote_ip: remote_ip(conn),
        user_agent: user_agent(conn),
        ip_source: conn.private[:ip_source] || "socket",
        user: user(nil)
      })

    Logger.metadata(request_id: request_id)

    conn
    |> put_private(:wide_event, event)
    |> put_private(:wide_event_start, start)
    |> register_before_send(&finish/1)
  end

  def put(conn, key, value) when is_atom(key), do: put(conn, %{key => value})

  def put(conn, fields) when is_list(fields), do: put(conn, Map.new(fields))

  def put(conn, fields) when is_map(fields) do
    case conn.private[:wide_event] do
      %{} = event -> put_private(conn, :wide_event, Ztripwire.Log.merge(event, fields))
      _ -> conn
    end
  end

  defp finish(conn) do
    start = conn.private[:wide_event_start] || System.monotonic_time(:millisecond)
    duration = System.monotonic_time(:millisecond) - start
    status = conn.status || 0
    base = conn.private[:wide_event] || Ztripwire.Log.new()

    event =
      base
      |> Ztripwire.Log.merge(route(conn))
      |> Ztripwire.Log.merge(%{
        user: user(conn.assigns[:current_user]),
        status: status,
        status_code: status,
        duration_ms: duration,
        outcome: outcome(status, base)
      })

    level = if event.outcome == "error", do: :error, else: :info
    Ztripwire.Log.emit(level, event)
    put_private(conn, :wide_event, event)
  end

  defp route(conn) do
    case conn.private[:phoenix_route] do
      {module, _opts, _pipeline} ->
        %{route: inspect(module), action: action(conn.private[:phoenix_action])}

      _unrouted ->
        live_route(conn)
    end
  end

  defp live_route(conn) do
    case conn.private[:phoenix_live_view] do
      {view, _opts, _live_session} -> %{route: inspect(view), action: "live"}
      _none -> %{route: nil, action: nil}
    end
  end

  defp action(nil), do: nil
  defp action(value) when is_atom(value), do: Atom.to_string(value)
  defp action(value) when is_binary(value), do: value
  defp action(_value), do: nil

  defp user(%{id: id, name: name}), do: %{id: id, name: name}
  defp user(_user), do: nil

  defp outcome(status, base) do
    cond do
      has_error?(base) -> "error"
      sso_failure?(base) -> "error"
      is_integer(status) and status >= 500 -> "error"
      is_integer(status) and status >= 400 -> "client_error"
      true -> "success"
    end
  end

  defp has_error?(base) when is_map(base) do
    Map.get(base, :error) not in [nil, %{}] or Map.get(base, :reason) not in [nil, %{}] or
      Map.get(base, :errors) not in [nil, []]
  end

  defp has_error?(_), do: false

  defp sso_failure?(%{sso: %{outcome: outcome}})
       when outcome in ["failure", "invalid_state", "token_invalid", "store_failed"],
       do: true

  defp sso_failure?(_), do: false

  defp request_id(conn) do
    case get_resp_header(conn, "x-request-id") do
      [id | _] -> id
      [] -> "req_#{:erlang.unique_integer([:positive])}"
    end
  end

  defp remote_ip(conn), do: conn.remote_ip |> :inet.ntoa() |> to_string()

  defp user_agent(conn) do
    case get_req_header(conn, "user-agent") do
      [agent | _] ->
        agent
        |> String.replace(~r/[\x00-\x1F\x7F]/, " ")
        |> String.slice(0, 256)

      [] ->
        "unknown"
    end
  end
end
