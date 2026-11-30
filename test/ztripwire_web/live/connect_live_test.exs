defmodule ZtripwireWeb.ConnectLiveTest do
  use ZtripwireWeb.ConnCase, async: false

  @disabled [
    enabled: false,
    allowed_hosts: [],
    allow_http: false,
    poll_ms: 3_000,
    read_only: true
  ]

  @enabled [
    enabled: true,
    allowed_hosts: ["map.corp.net"],
    allow_http: false,
    poll_ms: 1_500,
    read_only: true
  ]

  setup do
    previous = Application.get_env(:ztripwire, :client)
    Application.put_env(:ztripwire, :client, @disabled)

    on_exit(fn ->
      if previous do
        Application.put_env(:ztripwire, :client, previous)
      else
        Application.delete_env(:ztripwire, :client)
      end
    end)

    :ok
  end

  test "answers 404 while the flag is off", %{conn: conn} do
    assert conn |> get("/connect") |> response(404)
  end

  test "the flag-off route does not fall through to the dashboard", %{conn: conn} do
    conn = get(conn, "/connect")

    assert conn.status == 404
    refute conn.resp_body =~ "Demo Corporation"
  end

  test "the client supervisor is not started while the flag is off" do
    refute Process.whereis(Ztripwire.Tripwire.Supervisor)
  end

  test "renders the effective policy while the flag is on", %{conn: conn} do
    Application.put_env(:ztripwire, :client, @enabled)

    {:ok, _view, html} = live(conn, "/connect")

    assert html =~ "Remote client"
    assert html =~ "map.corp.net"
    assert html =~ "1500 ms"
    assert html =~ "read-only"
    assert html =~ "refused"
  end

  test "reports an open allowlist as any public host", %{conn: conn} do
    Application.put_env(:ztripwire, :client, Keyword.put(@enabled, :allowed_hosts, []))

    {:ok, _view, html} = live(conn, "/connect")

    assert html =~ "any public host"
  end
end
