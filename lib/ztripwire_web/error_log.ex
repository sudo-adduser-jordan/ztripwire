defmodule ZtripwireWeb.ErrorLog do
  @event [:phoenix, :error_rendered]
  @handler_id {__MODULE__, :error_rendered}
  @frames 6

  def attach do
    _ = :telemetry.attach(@handler_id, @event, &__MODULE__.handle_event/4, nil)
    :ok
  end

  def detach do
    _ = :telemetry.detach(@handler_id)
    :ok
  end

  def handle_event(@event, _measurements, meta, _config) do
    conn = meta[:conn]
    status = meta[:status]

    if match?(%Plug.Conn{}, conn) and is_integer(status) and status >= 500 do
      _ =
        Ztripwire.Log.error(%{
          event: "request_error",
          status: status,
          status_code: status,
          outcome: "error",
          kind: meta[:kind],
          reason: Ztripwire.Log.error_from(meta[:reason]),
          stack: stack(meta[:stacktrace]),
          request_id: request_id(conn),
          method: conn.method,
          path: conn.request_path,
          route: route(conn)
        })
    end

    :ok
  rescue
    _ -> :ok
  end

  def handle_event(_event, _measurements, _meta, _config), do: :ok

  defp stack(stacktrace) when is_list(stacktrace) do
    stacktrace
    |> Enum.take(@frames)
    |> Enum.map(&Exception.format_stacktrace_entry/1)
  end

  defp stack(_stacktrace), do: []

  defp request_id(conn) do
    case conn.private[:wide_event] do
      %{request_id: request_id} -> request_id
      _none -> nil
    end
  end

  defp route(conn) do
    case conn.private[:phoenix_route] do
      {module, _opts, _pipeline} -> inspect(module)
      _unrouted -> live_route(conn)
    end
  end

  defp live_route(conn) do
    case conn.private[:phoenix_live_view] do
      {view, _opts, _live_session} -> inspect(view)
      _none -> nil
    end
  end
end
