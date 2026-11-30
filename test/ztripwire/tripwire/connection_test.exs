defmodule Ztripwire.Tripwire.ConnectionTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Tripwire.Connection
  alias Ztripwire.Tripwire.Store
  alias Ztripwire.TripwireStub

  @target %{
    scheme: "https",
    host: "map.corp.net",
    port: 443,
    path: "",
    base: "https://map.corp.net"
  }

  setup do
    previous = Application.get_env(:ztripwire, :client)
    TripwireStub.put_fixture(%{TripwireStub.default_fixture() | listener: self()})

    Application.put_env(:ztripwire, :client,
      enabled: true,
      allowed_hosts: [],
      allow_http: false,
      poll_ms: 60_000,
      read_only: true,
      req_options: [plug: {Req.Test, TripwireStub}]
    )

    Req.Test.stub(TripwireStub, fn conn -> TripwireStub.call(conn, []) end)

    start_supervised!(Ztripwire.Tripwire.Supervisor)

    on_exit(fn ->
      TripwireStub.clear()
      Application.put_env(:ztripwire, :client, previous)
    end)

    :ok
  end

  defp connect(id \\ "conn-1", opts \\ []) do
    Phoenix.PubSub.subscribe(Ztripwire.PubSub, Connection.topic(id))

    {:ok, pid} =
      Connection.start(
        Keyword.merge([id: id, target: @target, username: "pilot", password: "hunter2"], opts)
      )

    pid
  end

  defp fixture(attrs) do
    TripwireStub.put_fixture(
      TripwireStub.default_fixture()
      |> Map.merge(Map.new(attrs))
      |> Map.put(:listener, self())
    )
  end

  test "logs in, stores the character and the masks, then reads the chain" do
    pid = connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000

    assert Connection.status("conn-1") == :connected
    assert {:ok, character} = Store.get("conn-1", :character)
    assert character.name == "Pilot One"
    assert {:ok, "98000001.2"} = Store.get("conn-1", :mask)
    assert {:ok, "2.5.1"} = Store.get("conn-1", :version)
    assert [%{"mask" => "98000001.2"}] = Connection.masks("conn-1")

    snapshot = Connection.snapshot("conn-1")
    assert map_size(snapshot["signatures"]) == 1
    assert snapshot["wormholes"]["7"]["initialID"] == 1

    assert Process.alive?(pid)
  end

  test "the first read asks for the full chain" do
    connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000
    assert_received {:request, "POST", "/refresh.php", params}
    assert params["mode"] == "init"
    assert params["instance"] == "conn-1"
  end

  test "a later read asks with the change counters" do
    pid = connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000
    assert_receive {:request, "POST", "/refresh.php", %{"mode" => "init"}}

    send(pid, :poll)

    assert_receive {:tripwire_updated, "conn-1"}, 2_000
    assert_receive {:request, "POST", "/refresh.php", params}
    assert params["mode"] == "refresh"
    assert params["signatureCount"] == "1"
    assert params["signatureTime"] == "2026-11-29 10:00:00"
    assert params["commentCount"] == "0"
  end

  test "every read carries the session cookie" do
    connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000

    assert_received {:request, "POST", "/refresh.php", _params}
    assert_received {:request, "POST", "/masks.php", _masks_params}
  end

  test "a rejected password is stored as a failure and announced" do
    connect("conn-2", password: "wrong")

    assert_receive {:tripwire_failed, {:login_failed, "Password incorrect."}}, 2_000
    assert Connection.status("conn-2") == {:failed, {:login_failed, "Password incorrect."}}
    assert Connection.snapshot("conn-2") == nil
  end

  test "an expired session is announced and stops polling" do
    Application.put_env(
      :ztripwire,
      :client,
      Keyword.put(Application.get_env(:ztripwire, :client), :poll_ms, 40)
    )

    pid = connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000

    fixture(session_valid: false)
    send(pid, :poll)

    assert_receive {:tripwire_session_expired, "conn-1"}, 2_000
    assert Connection.status("conn-1") == :session_expired
    refute_receive {:tripwire_updated, "conn-1"}, 200
  end

  test "a transport failure is stored as a retryable error and announced" do
    pid = connect()
    assert_receive {:tripwire_updated, "conn-1"}, 2_000

    Req.Test.stub(TripwireStub, &Req.Test.transport_error(&1, :timeout))
    send(pid, :poll)

    assert_receive {:tripwire_failed, :timeout}, 2_000
    assert Connection.status("conn-1") == {:error, :timeout}
  end

  test "retry reconnects after a transport failure" do
    pid = connect("conn-3")
    assert_receive {:tripwire_updated, "conn-3"}, 2_000

    Req.Test.stub(TripwireStub, &Req.Test.transport_error(&1, :timeout))
    send(pid, :poll)
    assert_receive {:tripwire_failed, :timeout}, 2_000

    Req.Test.stub(TripwireStub, fn conn -> TripwireStub.call(conn, []) end)
    assert :ok = Connection.retry("conn-3")

    assert_receive {:tripwire_updated, "conn-3"}, 2_000
    assert Connection.status("conn-3") == :connected
  end
end
