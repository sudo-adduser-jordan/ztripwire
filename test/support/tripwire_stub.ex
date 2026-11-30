defmodule Ztripwire.TripwireStub do
  @behaviour Plug

  @key :ztripwire_tripwire_stub_fixture
  @session "stub-session"

  def default_fixture do
    %{
      version: "2.5.1",
      username: "pilot",
      password: "hunter2",
      character_id: 90_000_001,
      character_name: "Pilot One",
      corporation_id: 98_000_001,
      corporation_name: "Corp One",
      mask: "98000001.2",
      masks: [%{"mask" => "98000001.2", "label" => "Corp One", "owner" => false, "img" => nil}],
      signatures: %{
        "1" => %{
          "id" => 1,
          "signatureID" => "abc123",
          "systemID" => 31_000_001,
          "type" => "wormhole",
          "name" => "XYZ-123",
          "lifeLength" => 259_200,
          "lifeTime" => "2026-11-29 10:00:00",
          "lifeLeft" => "2026-12-02 10:00:00",
          "modifiedTime" => "2026-11-29 10:00:00",
          "maskID" => "98000001.2"
        }
      },
      wormholes: %{
        "7" => %{
          "id" => 7,
          "initialID" => 1,
          "secondaryID" => 2,
          "type" => "K162",
          "parent" => "initial",
          "life" => "stable",
          "mass" => "stable"
        }
      },
      comments: [],
      session_valid: true,
      listener: nil
    }
  end

  def put_fixture(fixture), do: Application.put_env(:ztripwire, @key, fixture)

  def clear, do: Application.delete_env(:ztripwire, @key)

  def fixture, do: Application.get_env(:ztripwire, @key) || default_fixture()

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    fixture = fixture()
    {:ok, body, conn} = Plug.Conn.read_body(conn)
    params = decode(conn, body)

    report(fixture, {:request, conn.method, conn.request_path, params})
    route(conn, fixture, params)
  end

  defp decode(%{method: "POST"}, body) when is_binary(body) and body != "" do
    URI.decode_query(body)
  end

  defp decode(_conn, _body), do: %{}

  defp route(%{method: "GET", request_path: "/"} = conn, fixture, _params) do
    conn
    |> Plug.Conn.put_resp_content_type("text/html")
    |> Plug.Conn.send_resp(200, page(fixture.version))
  end

  defp route(%{request_path: "/login.php"} = conn, fixture, params) do
    cond do
      params["mode"] != "login" ->
        json(conn, %{})

      params["username"] != fixture.username or params["password"] != fixture.password ->
        json(conn, %{"field" => "password", "error" => "Password incorrect."})

      true ->
        conn
        |> Plug.Conn.put_resp_header("set-cookie", "PHPSESSID=#{@session}; path=/")
        |> json(%{"result" => "success", "session" => session(fixture)})
    end
  end

  defp route(%{request_path: "/masks.php"} = conn, fixture, _params) do
    if authorized?(conn, fixture) do
      json(conn, %{"masks" => fixture.masks, "active" => 0})
    else
      Plug.Conn.send_resp(conn, 403, "")
    end
  end

  defp route(%{request_path: "/refresh.php"} = conn, fixture, params) do
    if authorized?(conn, fixture) do
      case params["mode"] do
        "init" -> json(conn, snapshot(fixture))
        _mode -> json(conn, %{"sync" => sync(), "occupied" => []})
      end
    else
      Plug.Conn.send_resp(conn, 403, "")
    end
  end

  defp route(%{request_path: "/occupants.php"} = conn, fixture, _params) do
    if authorized?(conn, fixture) do
      json(conn, %{
        "occupants" => [%{"characterName" => "Pilot One", "online" => 1, "docked" => 0}]
      })
    else
      Plug.Conn.send_resp(conn, 403, "")
    end
  end

  defp route(conn, _fixture, _params), do: Plug.Conn.send_resp(conn, 404, "")

  defp snapshot(fixture) do
    %{
      "sync" => sync(),
      "signatures" => fixture.signatures,
      "wormholes" => fixture.wormholes,
      "comments" => fixture.comments,
      "occupied" => [],
      "flares" => %{"flares" => [], "last_modified" => ""},
      "proccessTime" => "0.0100"
    }
  end

  defp session(fixture) do
    %{
      "userID" => 1,
      "username" => fixture.username,
      "characterID" => fixture.character_id,
      "characterName" => fixture.character_name,
      "corporationID" => fixture.corporation_id,
      "corporationName" => fixture.corporation_name,
      "admin" => 0,
      "super" => 0,
      "mask" => fixture.mask
    }
  end

  defp page(version) do
    """
    <!DOCTYPE html>
    <html>
    <head>
    <meta name="system" content="" />
    <meta name="server" content="stub.test" />
    <meta name="app_name" content="Tripwire" />
    <meta name="version" content="#{version}" />
    <title></title>
    </head>
    <body>Tripwire</body>
    </html>
    """
  end

  defp sync, do: "Nov 29, 2026 10:00:00 +0000"

  defp authorized?(conn, fixture) do
    fixture.session_valid && cookie_present?(conn)
  end

  defp cookie_present?(conn) do
    conn.req_headers
    |> Enum.filter(fn {name, _value} -> name == "cookie" end)
    |> Enum.any?(fn {_name, value} -> String.contains?(value, "PHPSESSID=#{@session}") end)
  end

  defp report(%{listener: pid}, message) when is_pid(pid), do: send(pid, message)

  defp report(_fixture, _message), do: :ok

  defp json(conn, body) do
    conn
    |> Plug.Conn.put_resp_content_type("application/json")
    |> Plug.Conn.send_resp(200, Jason.encode!(body))
  end
end
