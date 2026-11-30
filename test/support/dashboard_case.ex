defmodule ZtripwireWeb.DashboardCase do
  use ExUnit.CaseTemplate

  import ExUnit.Assertions
  import Phoenix.LiveViewTest

  alias ExUnit.Callbacks
  alias Ztripwire.{Accounts, Mapping, Masks, Systems}
  alias Ztripwire.Systems.Gates

  using do
    quote do
      @endpoint ZtripwireWeb.Endpoint

      use ZtripwireWeb, :verified_routes

      import Plug.Conn
      import Phoenix.ConnTest
      import Phoenix.LiveViewTest
      import ZtripwireWeb.DashboardCase

      alias Ztripwire.Accounts
      alias Ztripwire.Demo
      alias Ztripwire.Layouts
      alias Ztripwire.Mapping
      alias Ztripwire.Masks
      alias Ztripwire.Repo
      alias Ztripwire.Settings
      alias Ztripwire.Systems
      alias Ztripwire.Systems.Gates
    end
  end

  setup tags do
    Ztripwire.DataCase.setup_sandbox(tags)
    Ztripwire.RateLimit.reset()
    Ztripwire.Tracking.Presence.clear()

    {:ok, character} = Accounts.upsert_character(%{eve_id: 42_000, name: "Kariyo Astrien"})

    Callbacks.on_exit(&stop_trackers/0)

    {:ok, conn: Phoenix.ConnTest.build_conn(), character: character}
  end

  def open_settings(view) do
    view |> element("#settings-button") |> render_click()
  end

  def login(conn, character) do
    Plug.Test.init_test_session(conn, %{
      "current_user" => %{"id" => character.eve_id, "name" => character.name}
    })
  end

  def login_legacy(conn, character) do
    Plug.Test.init_test_session(conn, %{
      current_user: %{id: character.eve_id, name: character.name}
    })
  end

  def enable_pollers do
    previous = Application.get_env(:ztripwire, :pollers_enabled)
    Application.put_env(:ztripwire, :pollers_enabled, true)

    Callbacks.on_exit(fn ->
      Application.put_env(:ztripwire, :pollers_enabled, previous)
      Ztripwire.Tracking.stop_all_pollers()
    end)
  end

  def stop_trackers do
    Ztripwire.TrackingRegistry
    |> Registry.select([{{:"$1", :"$2", :_}, [], [:"$2"]}])
    |> Enum.each(&DynamicSupervisor.terminate_child(Ztripwire.Tracking.PollerSupervisor, &1))
  end

  def setup_with_system(%{character: character}, system_name) do
    {:ok, mask} = Masks.ensure_personal_mask(character)

    map =
      case Mapping.list_maps_for_mask(mask.id) do
        [] -> elem(Mapping.create_map(%{name: "Home", mask_id: mask.id}), 1)
        [existing | _] -> existing
      end

    {:ok, system} = Mapping.add_system_to_map(map, %{solar_system_id: 1, name: system_name})
    {mask, map, system}
  end

  def assert_jita_welcome_notes(map) do
    jita = Enum.find(Mapping.list_systems(map.mask_id), &(&1.name == "Jita"))

    assert jita
    assert [%{body: shortcuts}, %{body: markdown}] = Mapping.list_comments(jita.id)
    assert shortcuts =~ "# Shortcuts"
    assert markdown =~ "**Bold**"
  end

  def track_ship(character, map, system, ship_name) do
    {:ok, _} =
      Ztripwire.Tracking.TestPresence.ensure_started(character, map, system,
        ship_name: ship_name,
        ship_type_id: 587
      )
  end

  def guide_levels(view) do
    view
    |> element("#map")
    |> render()
    |> then(fn html ->
      ~r/data-guide-y="[-\d.]+"[^>]*>\s*(\d+)\s*<\/span>/
      |> Regex.scan(html, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(&String.to_integer/1)
    end)
  end

  def paste_without_old(view) do
    render_click(view, "global-paste", %{
      "text" => "NEW-002\tCosmic Signature\tSerpentis Frigate Den"
    })
  end

  def view_pos(map, system_id) do
    Map.fetch!(Mapping.view_positions(map), system_id)
  end

  def seed_catalog(entries) do
    Systems.Catalog.put_systems(entries)
    Callbacks.on_exit(fn -> Systems.Catalog.clear() end)
  end

  def seed_gates(links) do
    Gates.put_stargates(links)
    Callbacks.on_exit(fn -> Gates.clear() end)
  end

  def column_keys(html) do
    ~r/data-column="([a-z]+)"/
    |> Regex.scan(html, capture: :all_but_first)
    |> List.flatten()
  end

  def at(html, text) do
    {position, _length} = :binary.match(html, text)
    position
  end
end
