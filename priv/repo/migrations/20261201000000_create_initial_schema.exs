defmodule Ztripwire.Repo.Migrations.CreateInitialSchema do
  use Ecto.Migration

  @backend (case Ztripwire.Repo.__adapter__() do
              Ecto.Adapters.MyXQL -> :mysql
              Ecto.Adapters.Postgres -> :postgres
              _ -> :sqlite
            end)

  @table_options if @backend == :mysql,
                   do: [options: "ENGINE=InnoDB DEFAULT CHARSET=utf8mb4"],
                   else: []

  @now_expr (case @backend do
               :postgres -> "(now() AT TIME ZONE 'utc')"
               :mysql -> "UTC_TIMESTAMP()"
               _ -> "CURRENT_TIMESTAMP"
             end)

  @known_system_where (case @backend do
                         :postgres -> "unknown = false AND solar_system_id > 0"
                         _ -> "unknown = 0 AND solar_system_id > 0"
                       end)

  def up do
    create table(:users, @table_options) do
      timestamps(type: :utc_datetime)
    end

    create table(:characters, @table_options) do
      add :eve_id, :integer, null: false
      add :name, :string, null: false
      add :corporation_id, :integer
      add :alliance_id, :integer
      add :corporation_name, :string
      add :alliance_name, :string
      add :scopes, :map
      add :refresh_token, :binary
      add :last_login_at, :utc_datetime
      add :owner_hash, :string
      add :user_id, references(:users, on_delete: :nilify_all)
      add :is_admin, :boolean, default: false, null: false
      add :automapper, :boolean, default: true, null: false
      add :tracked, :boolean, default: true, null: false
      add :ship_on_chain, :boolean, default: true, null: false
      add :character_on_chain, :boolean, default: true, null: false
      add :signatures_added, :integer, default: 0, null: false
      add :signatures_updated, :integer, default: 0, null: false
      add :signatures_deleted, :integer, default: 0, null: false
      add :wormholes_added, :integer, default: 0, null: false
      add :wormholes_updated, :integer, default: 0, null: false
      add :wormholes_deleted, :integer, default: 0, null: false
      add :comments_added, :integer, default: 0, null: false
      add :comments_updated, :integer, default: 0, null: false
      add :comments_deleted, :integer, default: 0, null: false
      add :systems_visited, :integer, default: 0, null: false
      add :login_count, :integer, default: 0, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:characters, [:eve_id])
    create index(:characters, [:user_id])

    create table(:masks, @table_options) do
      add :name, :string, null: false
      add :kind, :string, null: false, default: "custom"
      add :owner_type, :string
      add :eve_group_id, :integer
      add :eve_owner_id, :integer
      add :owner_character_id, references(:characters, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:masks, [:owner_character_id])

    if @backend == :mysql do
      create unique_index(:masks, [:kind, :eve_group_id], name: :masks_kind_eve_group_id_index)
    else
      create unique_index(:masks, [:kind, :eve_group_id],
               where: "eve_group_id IS NOT NULL",
               name: :masks_kind_eve_group_id_index
             )
    end

    create table(:mask_corporations, @table_options) do
      add :mask_id, references(:masks, on_delete: :delete_all), null: false
      add :corporation_id, :integer, null: false
      add :name, :string

      timestamps(type: :utc_datetime)
    end

    create unique_index(:mask_corporations, [:mask_id, :corporation_id])
    create index(:mask_corporations, [:corporation_id])

    create table(:mask_memberships, @table_options) do
      add :mask_id, references(:masks, on_delete: :delete_all), null: false
      add :character_id, references(:characters, on_delete: :delete_all), null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:mask_memberships, [:mask_id, :character_id])
    create index(:mask_memberships, [:character_id])

    create table(:maps, @table_options) do
      add :name, :string, null: false
      add :mask_id, references(:masks, on_delete: :delete_all), null: false
      add :home_solar_system_id, :integer
      add :home_name, :string

      timestamps(type: :utc_datetime)
    end

    create index(:maps, [:mask_id])

    create table(:map_systems, @table_options) do
      add :mask_id, references(:masks, on_delete: :delete_all)
      add :solar_system_id, :integer, null: false
      add :name, :string, null: false
      add :alias, :string
      add :x, :float, default: 0.0
      add :y, :float, default: 0.0
      add :security, :float
      add :sys_class, :string
      add :favorite, :boolean, default: false, null: false
      add :effect, :string
      add :hidden_at, :utc_datetime
      add :unknown, :boolean, default: false, null: false
      add :detached, :boolean, default: false, null: false
      add :statics, :map

      timestamps(type: :utc_datetime)
    end

    create index(:map_systems, [:mask_id])
    create index(:map_systems, [:mask_id, :solar_system_id])

    if @backend == :mysql do
      execute("""
      ALTER TABLE map_systems
      ADD COLUMN known_key BIGINT GENERATED ALWAYS AS (
        IF(unknown = 0 AND solar_system_id > 0, solar_system_id, NULL)
      ) STORED
      """)

      create unique_index(:map_systems, [:mask_id, :known_key],
               name: :map_systems_mask_known_index
             )
    else
      create unique_index(:map_systems, [:mask_id, :solar_system_id],
               where: @known_system_where,
               name: :map_systems_mask_known_index
             )
    end

    create table(:map_connections, @table_options) do
      add :mask_id, references(:masks, on_delete: :delete_all)
      add :from_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :to_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :hole_type, :string
      add :mass_status, :string, default: "stable"
      add :time_status, :string, default: "stable"
      add :ship_size, :string
      add :parent, :string
      add :jumps, :integer
      add :source, :string, null: false, default: "manual"

      timestamps(type: :utc_datetime)
    end

    create index(:map_connections, [:from_system_id])
    create index(:map_connections, [:to_system_id])
    create index(:map_connections, [:mask_id])

    create unique_index(:map_connections, [:from_system_id, :to_system_id])

    create unique_index(:map_connections, [:to_system_id, :from_system_id],
             name: :map_connections_reverse_index
           )

    create table(:signatures, @table_options) do
      add :map_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :sig_id, :string, null: false
      add :kind, :string, null: false, default: "signature"
      add :type_name, :string
      add :type_id, :integer
      add :site_type, :string, default: "unknown"
      add :bookmark, :string
      add :life_length, :integer, default: 259_200
      add :expires_at, :utc_datetime
      add :source, :string, null: false, default: "manual"
      add :created_by_id, references(:characters, on_delete: :nilify_all)
      add :updated_by_id, references(:characters, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:signatures, [:map_system_id, :sig_id])
    create index(:signatures, [:map_system_id])

    create table(:comments, @table_options) do
      add :map_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :character_id, references(:characters, on_delete: :nilify_all)
      add_long_text(:body, null: false)
      add :mask_id, references(:masks, on_delete: :delete_all)
      add :sticky, :boolean, default: false, null: false
      add :updated_by_id, references(:characters, on_delete: :nilify_all)
      add :edited, :boolean, default: false, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:comments, [:map_system_id])
    create index(:comments, [:mask_id])
    create index(:comments, [:updated_by_id])

    create table(:map_permissions, @table_options) do
      add :map_id, references(:maps, on_delete: :delete_all), null: false
      add :mask_id, references(:masks, on_delete: :delete_all), null: false
      add :role, :string, null: false, default: "view"

      timestamps(type: :utc_datetime)
    end

    create unique_index(:map_permissions, [:map_id, :mask_id])

    create table(:flares, @table_options) do
      add :map_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :mask_id, references(:masks, on_delete: :delete_all)
      add :color, :string, null: false, default: "red"
      add :reason, :string
      add :life_length, :integer, null: false, default: 3600
      add :expires_at, :utc_datetime
      add :created_by_id, references(:characters, on_delete: :nilify_all)

      timestamps(type: :utc_datetime)
    end

    create index(:flares, [:map_system_id])
    create index(:flares, [:mask_id])

    create table(:system_stats, @table_options) do
      add :map_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :jumps, :integer, null: false, default: 0
      add :kills, :integer, null: false, default: 0
      add :visits, :integer, null: false, default: 0
      add :recorded_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create unique_index(:system_stats, [:map_system_id])

    create table(:connection_jumps, @table_options) do
      add :map_connection_id, references(:map_connections, on_delete: :delete_all), null: false
      add :character_name, :string, null: false
      add :to_system_id, references(:map_systems, on_delete: :nilify_all)
      add :ship_type, :string

      timestamps(type: :utc_datetime)
    end

    create index(:connection_jumps, [:map_connection_id])

    create table(:user_settings, @table_options) do
      add :character_id, references(:characters, on_delete: :delete_all)
      add :map_layout, :string, null: false, default: "top"
      add :show_row_guides, :boolean, null: false, default: true
      add :show_row_counts, :boolean, null: false, default: true
      add :show_jump_lines, :boolean, null: false, default: true
      add :show_line_glow, :boolean, null: false, default: true
      add :show_node_badges, :boolean, null: false, default: true
      add :line_weight, :integer, null: false, default: 2
      add :node_spacing, :integer, null: false, default: 100
      add :node_roundness, :string, null: false, default: "oval"
      add :map_scale, :integer, null: false, default: 100
      add :grid_locked, :boolean, null: false, default: true
      add :widget_system, :boolean, null: false, default: true
      add :widget_notes, :boolean, null: false, default: true
      add :widget_signatures, :boolean, null: false, default: true
      add :widget_map, :boolean, null: false, default: true
      add :include_thera, :boolean, null: false, default: false
      add :show_all, :boolean, null: false, default: false
      add :chart_range, :string, null: false, default: "24h"
      add :chart_view, :string, null: false, default: "graph"
      add :chart_hidden, :map, null: false
      add :favorite_systems, :map
      add :show_favorites, :boolean, null: false, default: false
      add :active_layout, :string
      add :widget_layout, :map
      add_long_text(:background_image)
      add :show_background_image, :boolean, null: false, default: true
      add :show_background_video, :boolean, null: false, default: true

      timestamps(type: :utc_datetime)
    end

    create unique_index(:user_settings, [:character_id])

    create table(:layouts, @table_options) do
      add :name, :string, null: false
      add :widgets, :map, null: false
      add :owner_character_id, references(:characters, on_delete: :delete_all)

      timestamps(type: :utc_datetime)
    end

    create unique_index(:layouts, [:owner_character_id, :name])

    create table(:branding, @table_options) do
      add :corporation_id, :integer
      add :name, :string

      timestamps(type: :utc_datetime)
    end

    create table(:map_view_systems, @table_options) do
      add :map_id, references(:maps, on_delete: :delete_all), null: false
      add :map_system_id, references(:map_systems, on_delete: :delete_all), null: false
      add :x, :float, default: 0.0
      add :y, :float, default: 0.0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:map_view_systems, [:map_id, :map_system_id])
    create index(:map_view_systems, [:map_system_id])

    create table(:system_activities, @table_options) do
      add :solar_system_id, :integer, null: false
      add :recorded_at, :utc_datetime, null: false
      add :ship_jumps, :integer, null: false, default: 0
      add :ship_kills, :integer, null: false, default: 0
      add :pod_kills, :integer, null: false, default: 0
      add :npc_kills, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:system_activities, [:solar_system_id, :recorded_at])
    create index(:system_activities, [:recorded_at])

    create table(:sde_version, [primary_key: false] ++ @table_options) do
      add :id, :integer, primary_key: true
      add :build_number, :integer
      add :release_date, :string
      add :synced_at, :utc_datetime
    end

    create table(:sde_regions, [primary_key: false] ++ @table_options) do
      add :region_id, :integer, primary_key: true
      add :name, :string, null: false
      add :faction_id, :integer
    end

    create table(:sde_constellations, [primary_key: false] ++ @table_options) do
      add :constellation_id, :integer, primary_key: true
      add :region_id, :integer
      add :name, :string, null: false
      add :faction_id, :integer
      add :wormhole_class_id, :integer
    end

    create table(:sde_systems, [primary_key: false] ++ @table_options) do
      add :solar_system_id, :integer, primary_key: true
      add :name, :string, null: false
      add :security, :float
      add :security_class, :string
      add :region_id, :integer
      add :constellation_id, :integer
      add :star_class, :string
      add :temperature, :float
      add :luminosity, :float
      add :radius, :float
      add :planet_count, :integer, default: 0, null: false
      add :moon_count, :integer, default: 0, null: false
      add :belt_count, :integer, default: 0, null: false
      add :station_count, :integer, default: 0, null: false
      add :effect, :string
      add :hub, :boolean, default: false, null: false
      add :border, :boolean, default: false, null: false
      add :corridor, :boolean, default: false, null: false
      add :regional, :boolean, default: false, null: false
      add :international, :boolean, default: false, null: false
      add :position_x, :float
      add :position_y, :float
    end

    create index(:sde_systems, [:name])
    create index(:sde_systems, [:region_id])
    create index(:sde_systems, [:constellation_id])

    create table(:sde_gates, @table_options) do
      add :from_id, :integer, null: false
      add :to_id, :integer, null: false
    end

    create unique_index(:sde_gates, [:from_id, :to_id])
    create index(:sde_gates, [:from_id])

    create table(:sde_stations, [primary_key: false] ++ @table_options) do
      add :station_id, :integer, primary_key: true
      add :solar_system_id, :integer
      add :owner_id, :integer
      add :owner_name, :string
      add :operation, :string
      add :type_id, :integer
      add :type_name, :string
      add :services, :map
    end

    create index(:sde_stations, [:solar_system_id])
    create index(:sde_stations, [:owner_id])

    create table(:sde_types, [primary_key: false] ++ @table_options) do
      add :type_id, :integer, primary_key: true
      add :name, :string, null: false
      add :group_id, :integer
      add :group_name, :string
      add :category_id, :integer
      add :category_name, :string
    end

    create index(:sde_types, [:category_id])
    create index(:sde_types, [:group_id])

    create table(:sde_factions, [primary_key: false] ++ @table_options) do
      add :faction_id, :integer, primary_key: true
      add :name, :string, null: false
    end

    if Application.get_env(:ztripwire, :seed_public_mask, true) do
      execute("""
      INSERT INTO masks (name, kind, inserted_at, updated_at)
      SELECT 'Public', 'public', #{@now_expr}, #{@now_expr}
      WHERE NOT EXISTS (SELECT 1 FROM masks WHERE kind = 'public')
      """)
    end
  end

  def down do
    drop table(:sde_factions)
    drop table(:sde_types)
    drop table(:sde_stations)
    drop table(:sde_gates)
    drop table(:sde_systems)
    drop table(:sde_constellations)
    drop table(:sde_regions)
    drop table(:sde_version)
    drop table(:system_activities)
    drop table(:map_view_systems)
    drop table(:branding)
    drop table(:layouts)
    drop table(:user_settings)
    drop table(:connection_jumps)
    drop table(:system_stats)
    drop table(:flares)
    drop table(:map_permissions)
    drop table(:comments)
    drop table(:signatures)
    drop table(:map_connections)
    drop table(:map_systems)
    drop table(:maps)
    drop table(:mask_memberships)
    drop table(:mask_corporations)
    drop table(:masks)
    drop table(:characters)
    drop table(:users)
  end

  defp add_long_text(name, opts \\ []) do
    if @backend == :sqlserver do
      add(name, :string, Keyword.put(opts, :size, :max))
    else
      add(name, :text, opts)
    end
  end
end
