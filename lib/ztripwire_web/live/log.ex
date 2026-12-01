defmodule ZtripwireWeb.Live.Log do
  import Phoenix.LiveView, only: [attach_hook: 4]

  @mount_event :ztripwire_log_mount
  @pending_event :ztripwire_log_pending
  @mounted_flag :ztripwire_log_mounted

  def on_mount(:default, _params, _session, socket) do
    socket =
      socket
      |> private_put(@mount_event, %{started_at: now_ms()})
      |> private_put(@mounted_flag, false)
      |> attach_hook(:ztripwire_log_event, :handle_event, &record_event/3)
      |> attach_hook(:ztripwire_log_render, :after_render, &finish/1)

    {:cont, socket}
  end

  defp record_event(event, params, socket) do
    socket =
      private_put(socket, @pending_event, %{
        event: event,
        started_at: now_ms(),
        param_keys: params |> Map.keys() |> Enum.sort()
      })

    {:cont, socket}
  end

  defp finish(socket) do
    case socket.private[@pending_event] do
      nil -> emit_mount(socket)
      pending -> socket |> private_put(@pending_event, nil) |> emit_event(pending)
    end
  end

  defp emit_mount(socket) do
    case {socket.private[@mounted_flag], socket.private[@mount_event]} do
      {false, %{started_at: started_at}} ->
        socket
        |> private_put(@mounted_flag, true)
        |> emit(
          Map.merge(common(socket), %{
            event: "live_view_mount",
            duration_ms: now_ms() - started_at
          })
        )

      _mounted ->
        socket
    end
  end

  defp emit_event(socket, %{event: event, started_at: started_at} = pending) do
    socket
    |> private_put(@mounted_flag, true)
    |> emit(
      Map.merge(common(socket), %{
        event: "live_view_event",
        live_event: event,
        param_keys: Map.get(pending, :param_keys, []),
        duration_ms: now_ms() - started_at
      })
    )
  end

  defp emit(socket, fields) do
    Ztripwire.Log.info(fields)
    socket
  end

  defp common(socket) do
    %{
      view: inspect(socket.view),
      request_id: request_id(),
      data_source: if(socket.assigns[:demo?], do: "demo", else: "db"),
      character_id: id_of(socket.assigns[:character]),
      eve_id: eve_id_of(socket.assigns[:character]),
      mask_id: id_of(socket.assigns[:mask]),
      map_id: id_of(socket.assigns[:map]),
      character_count: count_of(socket.assigns[:characters]),
      tracked_character_id: id_of(socket.assigns[:tracked_character])
    }
  end

  defp id_of(%{id: id}), do: id
  defp id_of(_value), do: nil

  defp request_id do
    case Logger.metadata()[:request_id] do
      nil ->
        id = "lv_#{:erlang.unique_integer([:positive])}"
        Logger.metadata(request_id: id)
        id

      id ->
        id
    end
  end

  defp eve_id_of(%{eve_id: eve_id}), do: eve_id
  defp eve_id_of(_value), do: nil

  defp count_of(list) when is_list(list), do: length(list)
  defp count_of(_value), do: nil

  defp private_put(socket, key, value) do
    %{socket | private: Map.put(socket.private, key, value)}
  end

  defp now_ms, do: System.monotonic_time(:millisecond)
end
