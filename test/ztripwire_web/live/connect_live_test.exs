defmodule ZtripwireWeb.ConnectLiveTest do
  use ZtripwireWeb.ConnCase, async: false

  alias Ztripwire.TripwireStub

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
    poll_ms: 60_000,
    read_only: true,
    req_options: [plug: {Req.Test, TripwireStub}]
  ]

  setup do
    previous = Application.get_env(:ztripwire, :client)
    Application.put_env(:ztripwire, :client, @disabled)

    on_exit(fn ->
      TripwireStub.clear()

      if previous do
        Application.put_env(:ztripwire, :client, previous)
      else
        Application.delete_env(:ztripwire, :client)
      end
    end)

    :ok
  end

  defp enable_client(opts \\ []) do
    Application.put_env(:ztripwire, :client, Keyword.merge(@enabled, opts))
    TripwireStub.put_fixture(%{TripwireStub.default_fixture() | listener: self()})
    Req.Test.stub(TripwireStub, fn conn -> TripwireStub.call(conn, []) end)
    start_supervised!(Ztripwire.Tripwire.Supervisor)
    :ok
  end

  defp submit(view, attrs) do
    params =
      Map.merge(
        %{
          "url" => "https://map.corp.net",
          "username" => "pilot",
          "password" => "hunter2",
          "read_only" => "true"
        },
        Map.new(attrs)
      )

    view |> form("#connect-form", connect: params) |> render_submit()
  end

  defp await(view, marker, attempts \\ 100) do
    html = render(view)

    cond do
      html =~ marker -> html
      attempts == 0 -> html
      true -> Process.sleep(20) && await(view, marker, attempts - 1)
    end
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

  test "renders the policy and an empty form while the flag is on", %{conn: conn} do
    enable_client()

    {:ok, _view, html} = live(conn, "/connect")

    assert html =~ "Remote client"
    assert html =~ "map.corp.net"
    assert html =~ "60000 ms"
    assert html =~ "read-only"
    assert html =~ "refused"
    assert html =~ "connect-form"
  end

  test "reports an open allowlist as any public host", %{conn: conn} do
    enable_client(allowed_hosts: [])

    {:ok, _view, html} = live(conn, "/connect")

    assert html =~ "any public host"
  end

  test "connects and then reads the chain", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{})
    assert html =~ "Pilot One (Corp One)"

    html = await(view, "Connected")
    assert html =~ "Connected"
    assert html =~ "1 signatures, 1 wormholes, 0 notes"
    assert html =~ "98000001.2"
  end

  test "a refused password is shown without leaving the form", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{"password" => "wrong"})

    assert html =~ "Password incorrect."
    assert html =~ "connect-form"
  end

  test "an unreachable server is reported", %{conn: conn} do
    enable_client()
    Req.Test.stub(TripwireStub, &Req.Test.transport_error(&1, :timeout))

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{})

    assert html =~ "The server did not answer in time"
    assert html =~ "connect-form"
  end

  test "an invalid address is reported without starting a connection", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{"url" => "http://map.corp.net"})

    assert html =~ "Plain HTTP is not allowed on this deployment"
  end

  test "a private address is refused", %{conn: conn} do
    enable_client(allowed_hosts: [])

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{"url" => "https://192.168.1.10"})

    assert html =~ "private or loopback"
  end

  test "a host outside the allowlist is refused", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{"url" => "https://other.corp.net"})

    assert html =~ "only allows the hosts configured for it"
  end

  test "a missing password is refused", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")

    html = submit(view, %{"password" => ""})

    assert html =~ "Enter your Tripwire password"
  end

  test "disconnecting stops the connection process", %{conn: conn} do
    enable_client()

    {:ok, view, _html} = live(conn, "/connect")
    submit(view, %{})
    await(view, "Connected")

    html = view |> element("#connect-disconnect") |> render_click()

    assert html =~ "connect-form"
    refute html =~ "Connected"

    connections = DynamicSupervisor.count_children(Ztripwire.Tripwire.ConnectionSupervisor)
    assert connections.active == 0
  end
end
