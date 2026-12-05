defmodule ZtripwireWeb.Plugs.WideEventTest do
  use ExUnit.Case, async: false

  alias ZtripwireWeb.Plugs.WideEvent

  defp emit(conn, status) do
    conn
    |> WideEvent.call([])
    |> Plug.Conn.send_resp(status, "")
    |> Map.fetch!(:private)
    |> Map.fetch!(:wide_event)
  end

  test "the event carries route, action, user and environment" do
    event =
      Plug.Test.conn(:get, "/dashboard")
      |> Plug.Conn.assign(:current_user, %{id: 99, name: "Pilot"})
      |> Plug.Conn.put_private(:phoenix_route, {ZtripwireWeb.DashboardLive, [], []})
      |> Plug.Conn.put_private(:phoenix_action, :index)
      |> emit(200)

    assert event.route == "ZtripwireWeb.DashboardLive"
    assert event.action == "index"
    assert event.user == %{id: 99, name: "Pilot"}
    assert event.status == 200
    assert event.outcome == "success"
    assert event.method == "GET"
    assert event.path == "/dashboard"
    assert String.starts_with?(event.request_id, "req_")
    assert is_number(event.duration_ms) and event.duration_ms >= 0
    assert event.env.environment == "test"
  end

  test "anonymous requests keep a null user and a null route" do
    event = Plug.Test.conn(:get, "/") |> emit(200)

    assert event.user == nil
    assert event.route == nil
    assert event.action == nil
    assert event.ip_source == "socket"
  end

  test "client errors stay at info level with a client_error outcome" do
    conn =
      Plug.Test.conn(:get, "/missing")
      |> Plug.Conn.put_private(:phoenix_route, {ZtripwireWeb.HomeController, [], []})
      |> Plug.Conn.put_private(:phoenix_action, :home)

    event = emit(conn, 404)

    assert event.status == 404
    assert event.outcome == "client_error"
    refute Ztripwire.Log.keep?(:info, event)
  end

  test "live routes resolve through the live view private" do
    event =
      Plug.Test.conn(:get, "/dashboard")
      |> Plug.Conn.put_private(:phoenix_live_view, {ZtripwireWeb.DashboardLive, [], nil})
      |> emit(200)

    assert event.route == "ZtripwireWeb.DashboardLive"
    assert event.action == "live"
  end

  test "put/2 and put/3 merge fields into the pending event" do
    conn =
      Plug.Test.conn(:get, "/dashboard")
      |> WideEvent.call([])
      |> WideEvent.put(:mask_id, 7)
      |> WideEvent.put(sso: %{outcome: "ok"})

    event =
      conn |> Plug.Conn.send_resp(200, "") |> Map.fetch!(:private) |> Map.fetch!(:wide_event)

    assert event.mask_id == 7
    assert event.sso == %{outcome: "ok"}
  end
end
