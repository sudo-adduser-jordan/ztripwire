defmodule ZtripwireWeb.ErrorLogTest do
  use ExUnit.Case, async: false
  import ExUnit.CaptureIO

  setup do
    base =
      Path.join(System.tmp_dir!(), "ztripwire-error-log-#{:erlang.unique_integer([:positive])}")

    error_path = Path.join(base, "errors")
    previous = Application.get_env(:ztripwire, Ztripwire.Log, [])

    Application.put_env(:ztripwire, Ztripwire.Log,
      service: "ztripwire-test",
      sample_rate: 0.0,
      retention_days: 14,
      test_path: Path.join(base, "test"),
      error_path: error_path
    )

    on_exit(fn ->
      Application.put_env(:ztripwire, Ztripwire.Log, previous)
      File.rm_rf!(base)
    end)

    {:ok, %{error_path: error_path}}
  end

  test "handle_event/4 records the exception behind a 500", %{error_path: error_path} do
    conn =
      Plug.Test.conn(:get, "/Jita")
      |> Plug.Conn.put_private(:wide_event, %{request_id: "req_500"})
      |> Plug.Conn.put_private(:phoenix_live_view, {ZtripwireWeb.DashboardLive, [], nil})

    meta = %{
      conn: conn,
      status: 500,
      kind: :error,
      reason: %RuntimeError{message: "boom"},
      stacktrace: [{Foo, :bar, 1, [file: ~c"lib/foo.ex", line: 3]}]
    }

    capture_io(fn ->
      assert :ok =
               ZtripwireWeb.ErrorLog.handle_event([:phoenix, :error_rendered], %{}, meta, nil)
    end)

    assert [event] = read_events(error_path)
    assert event["event"] == "request_error"
    assert event["status"] == 500
    assert event["request_id"] == "req_500"
    assert event["method"] == "GET"
    assert event["path"] == "/Jita"
    assert event["route"] == "ZtripwireWeb.DashboardLive"
    assert event["reason"]["message"] == "boom"
    assert [frame] = event["stack"]
    assert frame =~ "Foo.bar/1"
  end

  test "handle_event/4 ignores client errors", %{error_path: error_path} do
    meta = %{
      conn: Plug.Test.conn(:get, "/"),
      status: 404,
      kind: :error,
      reason: %RuntimeError{message: "nope"},
      stacktrace: []
    }

    assert :ok = ZtripwireWeb.ErrorLog.handle_event([:phoenix, :error_rendered], %{}, meta, nil)
    assert read_events(error_path) == []
  end

  test "handle_event/4 survives a missing conn", %{error_path: error_path} do
    meta = %{conn: nil, status: 500, kind: :exit, reason: :killed, stacktrace: []}

    assert :ok = ZtripwireWeb.ErrorLog.handle_event([:phoenix, :error_rendered], %{}, meta, nil)
    assert read_events(error_path) == []
  end

  test "the request error handler is attached at boot" do
    ids = Enum.map(:telemetry.list_handlers([:phoenix, :error_rendered]), & &1.id)
    assert {ZtripwireWeb.ErrorLog, :error_rendered} in ids
  end

  defp read_events(dir) do
    dir
    |> Path.join("*.jsonl")
    |> Path.wildcard()
    |> Enum.flat_map(&(&1 |> File.read!() |> String.split("\n", trim: true)))
    |> Enum.map(&Jason.decode!/1)
  end
end
