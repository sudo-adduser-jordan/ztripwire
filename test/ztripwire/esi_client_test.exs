defmodule Ztripwire.ESI.ClientTest do
  use ExUnit.Case, async: false

  alias Ztripwire.ESI
  alias Ztripwire.ESI.Client

  setup do
    Ztripwire.TestEnv.put_app_env(
      :ztripwire,
      Ztripwire.ESI,
      base_url: "https://esi.test/latest",
      user_agent: "Ztripwire/1.0 (test@example.com)",
      compatibility_date: "2026-05-18",
      cache: true,
      req_options: [plug: {Req.Test, __MODULE__}]
    )

    Client.clear()
    on_exit(&Client.clear/0)

    :ok
  end

  test "sends identifying headers and serves repeated calls from the cache" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:headers, conn.req_headers})

      conn
      |> Plug.Conn.put_resp_header("cache-control", "public, max-age=60")
      |> Plug.Conn.put_resp_header("etag", ~s("v1"))
      |> Req.Test.json(%{"name" => "Jita"})
    end)

    assert {:ok, %{"name" => "Jita"}} = ESI.get_system(30_000_142)
    assert {:ok, %{"name" => "Jita"}} = ESI.get_system(30_000_142)

    assert_received {:headers, headers}
    refute_received {:headers, _}

    assert {"user-agent", "Ztripwire/1.0 (test@example.com)"} in headers
    assert {"x-compatibility-date", "2026-05-18"} in headers
    assert {"accept", "application/json"} in headers
  end

  test "caller headers override defaults without duplicating header names" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:headers, conn.req_headers})
      Req.Test.json(conn, %{})
    end)

    assert {:ok, %{}} =
             Client.get("/universe/systems/30000142/",
               subject: :public,
               headers: [{"user-agent", "Custom/1.0"}, {"X-Trace", "abc"}]
             )

    assert_received {:headers, headers}

    user_agents =
      Enum.filter(headers, fn {name, _value} -> String.downcase(name) == "user-agent" end)

    assert user_agents == [{"user-agent", "Custom/1.0"}]

    assert Enum.any?(headers, fn {name, value} ->
             String.downcase(name) == "x-trace" and value == "abc"
           end)
  end

  test "revalidates a stale entry with If-None-Match and reuses the body on 304" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:headers, conn.req_headers})

      case Plug.Conn.get_req_header(conn, "if-none-match") do
        [~s("v1")] ->
          conn
          |> Plug.Conn.put_resp_header("cache-control", "public, max-age=60")
          |> Plug.Conn.put_resp_header("etag", ~s("v1"))
          |> Plug.Conn.send_resp(304, "")

        _ ->
          conn
          |> Plug.Conn.put_resp_header("cache-control", "public, max-age=60")
          |> Plug.Conn.put_resp_header("etag", ~s("v1"))
          |> Req.Test.json(%{"name" => "Jita"})
      end
    end)

    assert {:ok, %{"name" => "Jita"}} =
             Client.get("/universe/systems/30000142/", subject: :public)

    Client.expire(:get, "/universe/systems/30000142/", :public)

    assert {:ok, %{"name" => "Jita"}} =
             Client.get("/universe/systems/30000142/", subject: :public)

    assert_received {:headers, _first}
    assert_received {:headers, second}
    assert {"if-none-match", ~s("v1")} in second
  end

  test "backs off after a rate limited response" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:requested, conn.request_path})

      conn
      |> Plug.Conn.put_resp_header("retry-after", "60")
      |> Plug.Conn.put_resp_header("x-ratelimit-group", "char-location")
      |> Plug.Conn.put_resp_header("x-ratelimit-limit", "1200/15m")
      |> Plug.Conn.put_resp_header("x-ratelimit-remaining", "0")
      |> Plug.Conn.send_resp(429, "")
    end)

    assert {:error, {:rate_limited, 60}} =
             Client.get("/characters/1/location/", subject: 1, token: "token")

    assert_received {:requested, _}

    assert {:error, {:rate_limited, _seconds}} =
             Client.get("/characters/1/location/", subject: 1, token: "token")

    refute_received {:requested, _}
  end

  test "uses the corrected sovereignty route" do
    Req.Test.stub(__MODULE__, fn conn ->
      assert conn.request_path == "/latest/sovereignty/map/"
      Req.Test.json(conn, [])
    end)

    assert {:ok, []} = ESI.get_sovereignty_map()
  end

  test "blocks requests when the ESI error limit is exhausted" do
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:requested, conn.request_path})

      conn
      |> Plug.Conn.put_resp_header("x-esi-error-limit-remain", "0")
      |> Plug.Conn.put_resp_header("x-esi-error-limit-reset", "30")
      |> Plug.Conn.send_resp(420, "")
    end)

    assert {:error, {:rate_limited, 30}} = ESI.get_status()
    assert_received {:requested, _}
    assert {:error, {:rate_limited, _seconds}} = ESI.get_status()
    refute_received {:requested, _}
  end

  test "applies a per-source quota so pollers outlive interactive traffic" do
    Ztripwire.TestEnv.put_app_env(
      :ztripwire,
      Ztripwire.ESI,
      Keyword.merge(Application.get_env(:ztripwire, Ztripwire.ESI),
        interactive_quota: 1,
        poller_quota: 10
      )
    )

    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, {:requested, conn.request_path})
      Req.Test.json(conn, %{"ok" => true})
    end)

    assert {:ok, %{"ok" => true}} = Client.get("/test/a", subject: :public)
    assert {:error, {:rate_limited, _}} = Client.get("/test/b", subject: :public)
    assert {:ok, %{"ok" => true}} = Client.get("/test/c", subject: :public, source: :poller)

    assert_received {:requested, "/latest/test/a"}
    refute_received {:requested, "/latest/test/b"}
    assert_received {:requested, "/latest/test/c"}
  end

  test "reserves part of the rate-limit group for pollers" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn
      |> Plug.Conn.put_resp_header("x-ratelimit-group", "grp")
      |> Plug.Conn.put_resp_header("x-ratelimit-limit", "100/15m")
      |> Plug.Conn.put_resp_header("x-ratelimit-remaining", "5")
      |> Req.Test.json(%{"ok" => true})
    end)

    assert {:ok, _} = Client.get("/test/a", subject: :public)
    assert {:error, {:rate_limited, _}} = Client.get("/test/a", subject: :public)
    assert {:ok, _} = Client.get("/test/a", subject: :public, source: :poller)
  end

  test "maps server errors to status tuples without retrying" do
    disable_retries()
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, :esi_requested)
      Plug.Conn.send_resp(conn, 500, "boom")
    end)

    assert {:error, {500, "boom"}} = Client.get("/status/", subject: :public)
    assert_received :esi_requested
    refute_received :esi_requested
  end

  test "maps transport failures to errors without retrying" do
    disable_retries()
    parent = self()

    Req.Test.stub(__MODULE__, fn conn ->
      send(parent, :esi_requested)
      Req.Test.transport_error(conn, :econnrefused)
    end)

    assert {:error, %Req.TransportError{reason: :econnrefused}} =
             Client.get("/status/", subject: :public)

    assert_received :esi_requested
    refute_received :esi_requested
  end

  defp disable_retries do
    config = Application.get_env(:ztripwire, Ztripwire.ESI)
    req_options = config |> Keyword.fetch!(:req_options) |> Keyword.put(:retry, false)

    Ztripwire.TestEnv.put_app_env(
      :ztripwire,
      Ztripwire.ESI,
      Keyword.put(config, :req_options, req_options)
    )
  end
end
