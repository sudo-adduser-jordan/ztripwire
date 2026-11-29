defmodule ZtripwireWeb.LiveLogTest do
  use ZtripwireWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    base =
      Path.join(System.tmp_dir!(), "ztripwire-live-log-#{:erlang.unique_integer([:positive])}")

    test_path = Path.join(base, "test")
    error_path = Path.join(base, "errors")
    previous = Application.get_env(:ztripwire, Ztripwire.Log, [])

    Application.put_env(:ztripwire, Ztripwire.Log,
      service: "ztripwire-live",
      sample_rate: 1.0,
      retention_days: 14,
      test_path: test_path,
      error_path: error_path
    )

    on_exit(fn ->
      Application.put_env(:ztripwire, Ztripwire.Log, previous)
      File.rm_rf!(base)
    end)

    {:ok, test_path: test_path}
  end

  test "the dashboard logs one wide event per mount and per user event", %{
    conn: conn,
    test_path: test_path
  } do
    {:ok, view, _html} = live(conn, ~p"/dashboard")
    view |> element("#settings-button") |> render_click()

    events = read_events(test_path)

    mount = Enum.find(events, &(&1["event"] == "live_view_mount"))
    assert mount["view"] == "ZtripwireWeb.DashboardLive"
    assert mount["data_source"] == "demo"
    assert Map.has_key?(mount, "character_id")
    assert Map.has_key?(mount, "character_count")
    assert is_integer(mount["duration_ms"])

    click =
      Enum.find(
        events,
        &(&1["event"] == "live_view_event" and &1["live_event"] == "toggle-settings")
      )

    assert click
    assert click["view"] == "ZtripwireWeb.DashboardLive"
    assert click["data_source"] == "demo"
    assert is_list(click["param_keys"])
    assert is_integer(click["duration_ms"])
  end

  defp read_events(test_path) do
    test_path
    |> Path.join("*.jsonl")
    |> Path.wildcard()
    |> Enum.flat_map(fn file ->
      file
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&Jason.decode!/1)
    end)
  end
end
