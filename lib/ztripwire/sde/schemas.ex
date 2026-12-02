defmodule Ztripwire.Sde.Constellation do
  use Ecto.Schema

  @primary_key {:constellation_id, :integer, autogenerate: false}
  schema "sde_constellations" do
    field :region_id, :integer
    field :name, :string
    field :faction_id, :integer
    field :wormhole_class_id, :integer
  end
end

defmodule Ztripwire.Sde.Faction do
  use Ecto.Schema

  @primary_key {:faction_id, :integer, autogenerate: false}
  schema "sde_factions" do
    field :name, :string
  end
end

defmodule Ztripwire.Sde.Gate do
  use Ecto.Schema

  schema "sde_gates" do
    field :from_id, :integer
    field :to_id, :integer
  end
end

defmodule Ztripwire.Sde.Region do
  use Ecto.Schema

  @primary_key {:region_id, :integer, autogenerate: false}
  schema "sde_regions" do
    field :name, :string
    field :faction_id, :integer
  end
end

defmodule Ztripwire.Sde.Station do
  use Ecto.Schema

  @primary_key {:station_id, :integer, autogenerate: false}
  schema "sde_stations" do
    field :solar_system_id, :integer
    field :owner_id, :integer
    field :owner_name, :string
    field :operation, :string
    field :type_id, :integer
    field :type_name, :string
    field :services, Ztripwire.EctoTypes.List, inner: :string, default: []
  end
end

defmodule Ztripwire.Sde.System do
  use Ecto.Schema

  @primary_key {:solar_system_id, :integer, autogenerate: false}
  schema "sde_systems" do
    field :name, :string
    field :security, :float
    field :security_class, :string
    field :region_id, :integer
    field :constellation_id, :integer
    field :star_class, :string
    field :temperature, :float
    field :luminosity, :float
    field :radius, :float
    field :planet_count, :integer, default: 0
    field :moon_count, :integer, default: 0
    field :belt_count, :integer, default: 0
    field :station_count, :integer, default: 0
    field :effect, :string
    field :hub, :boolean, default: false
    field :border, :boolean, default: false
    field :corridor, :boolean, default: false
    field :regional, :boolean, default: false
    field :international, :boolean, default: false
    field :position_x, :float
    field :position_y, :float
  end
end

defmodule Ztripwire.Sde.Type do
  use Ecto.Schema

  @primary_key {:type_id, :integer, autogenerate: false}
  schema "sde_types" do
    field :name, :string
    field :group_id, :integer
    field :group_name, :string
    field :category_id, :integer
    field :category_name, :string
  end
end

defmodule Ztripwire.Sde.Version do
  use Ecto.Schema

  @primary_key {:id, :integer, autogenerate: false}
  schema "sde_version" do
    field :build_number, :integer
    field :release_date, :string
    field :synced_at, :utc_datetime
  end
end
