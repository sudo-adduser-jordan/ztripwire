defmodule Ztripwire.SyncServerTest do
  use Ztripwire.DataCase, async: false

  import Ecto.Query

  alias Ztripwire.{ESI, Mapping, Masks, Repo, SyncServer}
  alias Ztripwire.Mapping.SystemActivity

  @solar_system_id 30_000_142

  setup do
    {:ok, mask} = Masks.create_mask(%{name: "Sync Mask", kind: "personal"})
    {:ok, map} = Mapping.create_map(%{name: "Home", mask_id: mask.id})

    {:ok, system} =
      Mapping.add_system_to_map(map, %{solar_system_id: @solar_system_id, name: "Jita"})

    previous = Application.get_env(:ztripwire, Ztripwire.ESI)

    Ztripwire.TestEnv.put_app_env(
      :ztripwire,
      Ztripwire.ESI,
      Keyword.put(previous, :req_options, plug: {Req.Test, __MODULE__})
    )

    %{system: system}
  end

  defp stub_activity do
    Req.Test.stub(__MODULE__, fn conn ->
      case conn.request_path do
        "/latest/universe/system_jumps/" ->
          Req.Test.json(conn, [%{"system_id" => @solar_system_id, "ship_jumps" => 42}])

        "/latest/universe/system_kills/" ->
          Req.Test.json(conn, [
            %{
              "system_id" => @solar_system_id,
              "ship_kills" => 7,
              "pod_kills" => 2,
              "npc_kills" => 11
            }
          ])

        other ->
          flunk("unexpected ESI request #{other}")
      end
    end)
  end

  test "records system stats and activity history without touching visit counts", %{
    system: system
  } do
    stub_activity()
    {:ok, _stat} = Mapping.upsert_system_stat(system, %{visits: 9})

    assert :ok = SyncServer.sync_activity()

    stat = Mapping.get_system_stat(system.id)
    assert stat.visits == 9
    assert stat.jumps == 42
    assert stat.kills == 7

    rows =
      Repo.all(from(a in SystemActivity, where: a.solar_system_id == ^@solar_system_id))

    assert [row] = rows
    assert row.ship_jumps == 42
    assert row.ship_kills == 7
    assert row.pod_kills == 2
    assert row.npc_kills == 11
  end

  test "records zeroed history and no stats when ESI is unavailable", %{system: system} do
    disable_retries()
    Req.Test.stub(__MODULE__, fn conn -> Plug.Conn.send_resp(conn, 503, "") end)

    assert :ok = SyncServer.sync_activity()

    refute Mapping.get_system_stat(system.id)

    assert [row] = Repo.all(SystemActivity)
    assert row.solar_system_id == @solar_system_id
    assert row.ship_jumps == 0
    assert row.ship_kills == 0
  end

  test "init returns ready state without deferring work" do
    assert {:ok, _state} = SyncServer.init([])
  end

  test "fetches through the shared ESI client" do
    stub_activity()
    assert {:ok, [%{"system_id" => @solar_system_id}]} = ESI.get_system_jumps()
  end

  test "prunes expired signatures during the activity sync", %{system: system} do
    stub_activity()

    {:ok, _signature} =
      %Mapping.Signature{}
      |> Mapping.Signature.changeset(%{
        map_system_id: system.id,
        sig_id: "ABC-123",
        site_type: "wormhole",
        type_name: "K162",
        life_length: 60,
        expires_at: DateTime.add(DateTime.utc_now(), -60, :second)
      })
      |> Repo.insert()

    assert :ok = SyncServer.sync_activity()
    refute Repo.get_by(Mapping.Signature, map_system_id: system.id, sig_id: "ABC-123")
  end

  defp disable_retries do
    previous = Application.get_env(:ztripwire, Ztripwire.ESI)
    options = previous |> Keyword.fetch!(:req_options) |> Keyword.put(:retry, false)

    Application.put_env(:ztripwire, Ztripwire.ESI, Keyword.put(previous, :req_options, options))
    on_exit(fn -> Application.put_env(:ztripwire, Ztripwire.ESI, previous) end)
  end
end
