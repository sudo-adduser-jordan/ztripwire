defmodule Ztripwire.TestFixtures do
  alias Ztripwire.Mapping
  alias Ztripwire.Mapping.{Comment, Signature}
  alias Ztripwire.Masks
  alias Ztripwire.Repo

  def demo_mask do
    {:ok, mask} = Masks.create_mask(%{name: "Demo Mask", kind: "demo"})
    mask
  end

  def seed_demo_map(mask) do
    state = Ztripwire.Demo.fixture()
    primary_mask_id = hd(state.maps).mask_id

    systems = Enum.filter(state.systems, &(&1.mask_id == primary_mask_id))
    system_ids = MapSet.new(systems, & &1.id)

    connections = Enum.filter(state.connections, &(&1.mask_id == primary_mask_id))
    signatures = Enum.filter(state.signatures, &MapSet.member?(system_ids, &1.map_system_id))
    comments = Enum.filter(state.comments, &MapSet.member?(system_ids, &1.map_system_id))

    {:ok, map} =
      Mapping.create_map(%{
        name: "Demo",
        mask_id: mask.id,
        home_solar_system_id: 31_000_001,
        home_name: "J150321"
      })

    ids =
      Enum.reduce(systems, %{}, fn system, acc ->
        attrs = %{
          solar_system_id: system.solar_system_id,
          name: system.name,
          alias: system.alias,
          security: system.security,
          sys_class: system.sys_class,
          effect: system.effect,
          statics: system.statics,
          favorite: system.favorite,
          unknown: system.unknown,
          x: system.x,
          y: system.y
        }

        {:ok, inserted} = Mapping.add_system_to_map(map, attrs, fill?: false)
        Map.put(acc, system.id, inserted.id)
      end)

    Enum.each(connections, fn conn ->
      {:ok, _, _} =
        Mapping.upsert_connection(
          map.mask_id,
          Map.fetch!(ids, conn.from_system_id),
          Map.fetch!(ids, conn.to_system_id),
          %{
            hole_type: conn.hole_type,
            mass_status: conn.mass_status,
            time_status: conn.time_status
          }
        )
    end)

    Enum.each(signatures, fn signature ->
      attrs = %{
        map_system_id: Map.fetch!(ids, signature.map_system_id),
        sig_id: signature.sig_id,
        kind: signature.kind,
        site_type: signature.site_type,
        type_name: signature.type_name,
        bookmark: signature.bookmark,
        life_length: signature.life_length
      }

      %Signature{}
      |> Signature.changeset(attrs)
      |> Repo.insert!()
    end)

    Enum.each(comments, fn comment ->
      system_id = Map.fetch!(ids, comment.map_system_id)

      existing = system_id |> Mapping.list_comments() |> Enum.map(& &1.body)

      unless comment.body in existing do
        attrs = %{
          map_system_id: system_id,
          mask_id: mask.id,
          body: comment.body
        }

        %Comment{}
        |> Comment.changeset(attrs)
        |> Repo.insert!()
      end
    end)

    {:ok, map}
  end
end
