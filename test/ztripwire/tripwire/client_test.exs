defmodule Ztripwire.Tripwire.ClientTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Tripwire.Client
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
      poll_ms: 3_000,
      read_only: true,
      req_options: [plug: {Req.Test, TripwireStub}]
    )

    Req.Test.stub(TripwireStub, fn conn -> TripwireStub.call(conn, []) end)

    on_exit(fn ->
      TripwireStub.clear()
      Application.put_env(:ztripwire, :client, previous)
    end)

    :ok
  end

  defp session do
    {:ok, session} = Client.login(@target, "pilot", "hunter2")
    session
  end

  test "probe reads the version and app name from the landing page" do
    assert {:ok, %{version: "2.5.1", app_name: "Tripwire"}} = Client.probe(@target)
  end

  test "probe refuses a host that is not running Tripwire" do
    Req.Test.stub(TripwireStub, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("text/html")
      |> Plug.Conn.send_resp(200, "<html><body>nginx</body></html>")
    end)

    assert {:error, :not_tripwire} = Client.probe(@target)
  end

  test "probe reports an unreachable host" do
    Req.Test.stub(TripwireStub, &Req.Test.transport_error(&1, :timeout))

    assert {:error, :timeout} = Client.probe(@target)
  end

  test "login returns the session cookie and the character" do
    assert {:ok, session} = Client.login(@target, "pilot", "hunter2")

    assert session.cookies == %{"PHPSESSID" => "stub-session"}
    assert session.mask == "98000001.2"
    assert session.character.name == "Pilot One"
    assert session.character.id == 90_000_001
    assert session.character.admin == false
  end

  test "login posts the remember flag and the credentials form encoded" do
    assert {:ok, _session} = Client.login(@target, "pilot", "hunter2")

    assert_received {:request, "POST", "/login.php", params}
    assert params["mode"] == "login"
    assert params["username"] == "pilot"
    assert params["password"] == "hunter2"
    assert params["remember"] == "1"
  end

  test "login maps a rejected password to a login failure" do
    assert {:error, {:login_failed, "Password incorrect."}} =
             Client.login(@target, "pilot", "wrong")
  end

  test "login maps an html answer to a bad response" do
    Req.Test.stub(TripwireStub, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("text/html")
      |> Plug.Conn.send_resp(200, "<html>login</html>")
    end)

    assert {:error, :bad_response} = Client.login(@target, "pilot", "hunter2")
  end

  test "masks are read with the session cookie and refused without it" do
    assert {:ok, %{"masks" => [mask], "active" => 0}, _cookies} = Client.masks(session())
    assert mask["mask"] == "98000001.2"

    anonymous = %{target: @target, cookies: %{}}
    assert {:error, :unauthorized} = Client.masks(anonymous)
  end

  test "refresh returns the whole chain on the first call" do
    assert {:ok, body, _cookies} =
             Client.refresh(session(), %{mode: "init", systemID: 31_000_001})

    assert map_size(body["signatures"]) == 1
    assert body["wormholes"]["7"]["type"] == "K162"
    assert_received {:request, "POST", "/refresh.php", params}
    assert params["mode"] == "init"
    assert params["systemID"] == "31000001"
  end

  test "refresh drops nil parameters instead of sending empty fields" do
    assert {:ok, _body, _cookies} =
             Client.refresh(session(), %{mode: "refresh", systemName: nil, commentTime: nil})

    assert_received {:request, "POST", "/refresh.php", params}
    refute Map.has_key?(params, "systemName")
    refute Map.has_key?(params, "commentTime")
  end

  test "an expired session is reported as such and not as a generic failure" do
    assert {:error, :session_expired} =
             Client.refresh(%{target: @target, cookies: %{}}, %{mode: "init"})

    assert {:error, :session_expired} =
             Client.occupants(%{target: @target, cookies: %{}}, 31_000_001)
  end

  test "occupants sends the requested system" do
    assert {:ok, %{"occupants" => [occupant]}, _cookies} = Client.occupants(session(), 31_000_001)
    assert occupant["characterName"] == "Pilot One"
    assert_received {:request, "POST", "/occupants.php", params}
    assert params["systemID"] == "31000001"
  end
end
