defmodule Ztripwire.Tracking.PresenceTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Tracking.Presence

  setup do
    Presence.clear()
    on_exit(fn -> Presence.clear() end)
    :ok
  end

  test "counts each viewer once per character and removes them explicitly" do
    other =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    Presence.add_viewer(101, self())
    Presence.add_viewer(101, self())
    assert Presence.viewers(101) == 1

    Presence.add_viewer(101, other)
    assert Presence.viewers(101) == 2

    Presence.remove_viewer(101, other)
    assert Presence.viewers(101) == 1

    Presence.remove_viewer(101, self())
    assert Presence.viewers(101) == 0

    send(other, :stop)
  end

  test "delete clears viewer bookkeeping so a re-added viewer counts again" do
    Presence.add_viewer(303, self())
    assert Presence.viewers(303) == 1

    Presence.delete(303)
    assert Presence.viewers(303) == 0

    Presence.add_viewer(303, self())
    assert Presence.viewers(303) == 1
  end

  test "tracks one active mask/map per viewer and clears it on removal" do
    Presence.add_viewer(104, self(), %{mask_id: 1, map_id: 10})
    assert Presence.targets(104) == [%{mask_id: 1, map_id: 10}]

    Presence.set_target(104, self(), %{mask_id: 1, map_id: 11})
    assert Presence.targets(104) == [%{mask_id: 1, map_id: 11}]

    Presence.remove_viewer(104, self())
    assert Presence.targets(104) == []
  end

  test "deduplicates targets from several viewers" do
    other =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    Presence.add_viewer(105, self(), %{mask_id: 1, map_id: 10})
    Presence.add_viewer(105, other, %{mask_id: 1, map_id: 10})
    Presence.add_viewer(105, other, %{mask_id: 1, map_id: 11})

    assert Enum.sort(Presence.targets(105)) == [
             %{mask_id: 1, map_id: 10},
             %{mask_id: 1, map_id: 11}
           ]

    send(other, :stop)
  end

  test "drops every viewer when the dashboard process dies" do
    pid =
      spawn(fn ->
        receive do
          :stop -> :ok
        end
      end)

    Presence.add_viewer(102, pid)
    Presence.add_viewer(103, pid)
    assert Presence.viewers(102) == 1

    send(Presence, {:DOWN, make_ref(), :process, pid, :killed})
    Presence.sync()

    assert Presence.viewers(102) == 0
    assert Presence.viewers(103) == 0

    send(pid, :stop)
  end
end
