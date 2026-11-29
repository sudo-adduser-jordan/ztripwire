defmodule Ztripwire.StoreParityTest do
  use Ztripwire.DataCase, async: false

  alias Ztripwire.{Accounts, Data, Demo, Masks, TestFixtures}

  setup do
    state = Demo.fixture()
    demo_mask_id = hd(state.maps).mask_id
    demo_map = Enum.find(state.maps, &(&1.mask_id == demo_mask_id))

    {:ok, mask} = Masks.create_mask(%{name: "Parity", kind: "demo"})
    {:ok, db_map} = TestFixtures.seed_demo_map(mask)

    %{
      state: state,
      demo_mask_id: demo_mask_id,
      demo_map: demo_map,
      db_map: db_map,
      mask: mask
    }
  end

  test "the demo fixture and sqlite agree on the seeded chain", ctx do
    assert_parity(
      snapshot(ctx.state, ctx.demo_mask_id, ctx.demo_map),
      snapshot(:db, ctx.mask.id, ctx.db_map)
    )
  end

  test "the stores agree on the chain after a new connection", ctx do
    demo_pair = unconnected_pair(ctx.state, ctx.demo_mask_id)
    db_pair = unconnected_pair(:db, ctx.mask.id)

    assert {demo_from, demo_to} = demo_pair
    assert {db_from, db_to} = db_pair

    {_result, demo_state} =
      Data.upsert_connection(ctx.state, ctx.demo_mask_id, demo_from.id, demo_to.id, %{
        hole_type: "ZZZ"
      })

    {_result, :db} =
      Data.upsert_connection(:db, ctx.mask.id, db_from.id, db_to.id, %{hole_type: "ZZZ"})

    assert_parity(
      snapshot(demo_state, ctx.demo_mask_id, ctx.demo_map),
      snapshot(:db, ctx.mask.id, ctx.db_map)
    )
  end

  defp assert_parity(demo, db) do
    assert demo.systems == db.systems
    assert demo.connections == db.connections
    assert demo.signatures == db.signatures
    assert demo.comments == db.comments
  end

  test "the stores agree on the comment lifecycle", ctx do
    demo_system = system_named(ctx.state, ctx.demo_mask_id, "J150321")
    db_system = system_named(:db, ctx.mask.id, "J150321")
    demo_character = hd(Demo.characters(ctx.state))
    {:ok, db_character} = Accounts.upsert_character(%{eve_id: 90_001, name: "Parity Char"})

    {{:ok, demo_comment}, demo_state} =
      Data.create_comment(ctx.state, demo_system, %{body: "parity note"}, demo_character)

    {{:ok, db_comment}, :db} =
      Data.create_comment(:db, db_system, %{body: "parity note"}, db_character)

    assert bodies(demo_state, demo_system.id) == bodies(:db, db_system.id)

    {{:ok, _}, demo_state} =
      Data.update_comment(demo_state, demo_comment, %{body: "parity note edited"}, demo_character)

    {{:ok, _}, :db} =
      Data.update_comment(:db, db_comment, %{body: "parity note edited"}, db_character)

    assert bodies(demo_state, demo_system.id) == bodies(:db, db_system.id)

    {{:ok, demo_comment}, demo_state} =
      Data.update_comment(demo_state, demo_comment, %{sticky: true}, demo_character)

    {{:ok, db_comment}, :db} = Data.update_comment(:db, db_comment, %{sticky: true}, db_character)

    assert Enum.map(comments(demo_state, demo_system.id), & &1.sticky) ==
             Enum.map(comments(:db, db_system.id), & &1.sticky)

    {{:ok, _}, demo_state} = Data.delete_comment(demo_state, demo_comment, demo_character)
    {{:ok, _}, :db} = Data.delete_comment(:db, db_comment, db_character)

    assert bodies(demo_state, demo_system.id) == bodies(:db, db_system.id)
  end

  defp snapshot(store, mask_id, map) do
    systems = Data.list_chain_systems(store, map, false)
    names = systems |> Enum.map(& &1.name) |> Enum.sort()

    connections =
      store
      |> Data.list_connections_with_endpoints(mask_id)
      |> Enum.map(fn {conn, from, to} -> {pair(from.name, to.name), conn.hole_type} end)
      |> Enum.sort()

    signatures =
      systems
      |> Enum.map(fn system ->
        {system.name,
         store |> Data.list_signatures(system.id) |> Enum.map(& &1.sig_id) |> Enum.sort()}
      end)
      |> Enum.reject(fn {_name, sigs} -> sigs == [] end)
      |> Enum.sort()

    comments =
      systems
      |> Enum.map(fn system -> {system.name, bodies(store, system.id)} end)
      |> Enum.reject(fn {_name, list} -> list == [] end)
      |> Enum.sort()

    %{systems: names, connections: connections, signatures: signatures, comments: comments}
  end

  defp bodies(store, system_id) do
    store
    |> Data.list_comments(system_id)
    |> Enum.map(& &1.body)
    |> Enum.sort()
  end

  defp comments(store, system_id), do: Data.list_comments(store, system_id)

  defp pair(a, b) when a <= b, do: {a, b}
  defp pair(a, b), do: {b, a}

  defp unconnected_pair(store, mask_id) do
    connected =
      store
      |> Data.list_connections_with_endpoints(mask_id)
      |> Enum.map(fn {_conn, from, to} -> pair(from.id, to.id) end)
      |> MapSet.new()

    systems = Data.list_systems(store, mask_id)

    Enum.find_value(systems, fn a ->
      Enum.find_value(systems, fn b ->
        if a.id != b.id and not MapSet.member?(connected, pair(a.id, b.id)), do: {a, b}
      end)
    end)
  end

  defp system_named(store, mask_id, name) do
    Enum.find(Data.list_systems(store, mask_id), &(&1.name == name))
  end
end
