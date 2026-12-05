defmodule ZtripwireWeb.LiveLogTest do
  use ZtripwireWeb.ConnCase, async: false

  setup do
    {:ok, %{test_path: test_path}} = Ztripwire.LogCase.sandbox("ztripwire-live")
    {:ok, test_path: test_path}
  end

  test "the dashboard logs one wide event per mount and per user event", %{
    conn: conn,
    test_path: test_path
  } do
    {:ok, view, _html} = live(conn, ~p"/dashboard")
    view |> element("#settings-button") |> render_click()

    events = Ztripwire.LogCase.read_events(test_path)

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
end
