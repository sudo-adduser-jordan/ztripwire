defmodule Ztripwire.Mapping.Comment do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Mapping.MapSystem

  schema "comments" do
    field :body, :string
    field :sticky, :boolean, default: false
    field :edited, :boolean, default: false

    belongs_to :map_system, MapSystem
    belongs_to :character, Character
    belongs_to :updated_by, Character, foreign_key: :updated_by_id
    belongs_to :mask, Ztripwire.Masks.Mask

    timestamps(type: :utc_datetime)
  end

  def changeset(comment, attrs) do
    comment
    |> cast(attrs, [
      :map_system_id,
      :character_id,
      :updated_by_id,
      :mask_id,
      :body,
      :sticky,
      :edited
    ])
    |> validate_required([:map_system_id, :body])
    |> validate_length(:body, max: 20_000)
  end
end

defmodule Ztripwire.Mapping.ConnectionJump do
  use Ecto.Schema

  alias Ztripwire.Mapping.{MapConnection, MapSystem}

  schema "connection_jumps" do
    field :character_name, :string
    field :ship_type, :string

    belongs_to :map_connection, MapConnection
    belongs_to :to_system, MapSystem, foreign_key: :to_system_id

    timestamps(type: :utc_datetime)
  end
end

defmodule Ztripwire.Mapping.Flare do
  use Ecto.Schema

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Mapping.MapSystem
  alias Ztripwire.Masks.Mask

  schema "flares" do
    field :color, :string, default: "red"
    field :reason, :string
    field :life_length, :integer, default: 3600
    field :expires_at, :utc_datetime

    belongs_to :map_system, MapSystem
    belongs_to :mask, Mask
    belongs_to :created_by, Character, foreign_key: :created_by_id

    timestamps(type: :utc_datetime)
  end
end

defmodule Ztripwire.Mapping.Map do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Masks.Mask
  alias Ztripwire.Mapping.MapViewSystem

  schema "maps" do
    field :name, :string
    field :home_solar_system_id, :integer
    field :home_name, :string

    belongs_to :mask, Mask
    has_many :view_systems, MapViewSystem, on_delete: :delete_all

    timestamps(type: :utc_datetime)
  end

  def changeset(map, attrs) do
    map
    |> cast(attrs, [
      :name,
      :mask_id,
      :home_solar_system_id,
      :home_name
    ])
    |> validate_required([:name, :mask_id])
  end
end

defmodule Ztripwire.Mapping.MapConnection do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Mapping.MapSystem
  alias Ztripwire.Masks.Mask

  @mass_statuses ~w(stable destab critical)
  @time_statuses ~w(stable critical <1h)
  @ship_sizes ~w(mass medium small)

  schema "map_connections" do
    field :hole_type, :string
    field :mass_status, :string, default: "stable"
    field :time_status, :string, default: "stable"
    field :ship_size, :string
    field :parent, :string
    field :jumps, :integer
    field :source, :string, default: "manual"

    belongs_to :mask, Mask
    belongs_to :from_system, MapSystem, foreign_key: :from_system_id
    belongs_to :to_system, MapSystem, foreign_key: :to_system_id

    timestamps(type: :utc_datetime)
  end

  def changeset(connection, attrs) do
    connection
    |> cast(attrs, [
      :mask_id,
      :from_system_id,
      :to_system_id,
      :hole_type,
      :mass_status,
      :time_status,
      :ship_size,
      :parent,
      :jumps,
      :source
    ])
    |> validate_required([:mask_id, :from_system_id, :to_system_id])
    |> validate_number(:jumps, greater_than_or_equal_to: 0)
    |> validate_inclusion(:mass_status, @mass_statuses)
    |> validate_inclusion(:time_status, @time_statuses)
    |> validate_inclusion(:ship_size, @ship_sizes ++ [nil])
  end
end

defmodule Ztripwire.Mapping.MapSystem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Mapping.{Comment, MapViewSystem, Signature}
  alias Ztripwire.Masks.Mask

  schema "map_systems" do
    field :solar_system_id, :integer
    field :name, :string
    field :alias, :string
    field :security, :float
    field :sys_class, :string
    field :effect, :string
    field :statics, Ztripwire.EctoTypes.List, inner: :string, default: []
    field :favorite, :boolean, default: false
    field :unknown, :boolean, default: false
    field :detached, :boolean, default: false
    field :hidden_at, :utc_datetime
    field :x, :float, default: 0.0
    field :y, :float, default: 0.0

    belongs_to :mask, Mask

    has_many :view_systems, MapViewSystem, on_delete: :delete_all
    has_many :signatures, Signature, on_delete: :delete_all
    has_many :comments, Comment, on_delete: :delete_all

    timestamps(type: :utc_datetime)
  end

  def changeset(map_system, attrs) do
    map_system
    |> cast(attrs, [
      :mask_id,
      :solar_system_id,
      :name,
      :alias,
      :security,
      :sys_class,
      :effect,
      :statics,
      :favorite,
      :unknown,
      :detached,
      :hidden_at,
      :x,
      :y
    ])
    |> validate_required([:mask_id])
    |> require_known_fields()
    |> validate_number(:security, greater_than_or_equal_to: -1.0, less_than_or_equal_to: 1.0)
    |> validate_inclusion(:sys_class, Ztripwire.Systems.classes() ++ [nil])
    |> validate_inclusion(:effect, Ztripwire.Systems.effects() ++ [nil])
  end

  defp require_known_fields(changeset) do
    if get_field(changeset, :unknown) do
      changeset
    else
      validate_required(changeset, [:solar_system_id, :name])
    end
  end
end

defmodule Ztripwire.Mapping.MapViewSystem do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Mapping.{Map, MapSystem}

  schema "map_view_systems" do
    field :x, :float, default: 0.0
    field :y, :float, default: 0.0

    belongs_to :map, Map
    belongs_to :map_system, MapSystem

    timestamps(type: :utc_datetime)
  end

  def changeset(position, attrs) do
    position
    |> cast(attrs, [:map_id, :map_system_id, :x, :y])
    |> validate_required([:map_id, :map_system_id])
    |> unique_constraint([:map_id, :map_system_id])
  end
end

defmodule Ztripwire.Mapping.Signature do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Mapping.MapSystem

  @kinds ~w(anomaly signature)
  @site_types ~w(unknown combat data relic ore gas wormhole gate)

  schema "signatures" do
    field :sig_id, :string
    field :kind, :string, default: "signature"
    field :type_name, :string
    field :type_id, :integer
    field :site_type, :string, default: "unknown"
    field :bookmark, :string
    field :life_length, :integer, default: 259_200
    field :expires_at, :utc_datetime
    field :source, :string, default: "manual"

    belongs_to :map_system, MapSystem
    belongs_to :created_by, Character, foreign_key: :created_by_id
    belongs_to :updated_by, Character, foreign_key: :updated_by_id

    timestamps(type: :utc_datetime)
  end

  def changeset(signature, attrs) do
    signature
    |> cast(attrs, [
      :map_system_id,
      :sig_id,
      :kind,
      :type_name,
      :type_id,
      :site_type,
      :bookmark,
      :life_length,
      :expires_at,
      :inserted_at,
      :source,
      :created_by_id,
      :updated_by_id
    ])
    |> validate_required([:map_system_id, :sig_id])
    |> validate_number(:life_length, greater_than: 0)
    |> update_change(:sig_id, &String.upcase/1)
    |> validate_sig_id()
    |> validate_inclusion(:kind, @kinds)
    |> validate_inclusion(:site_type, @site_types)
    |> unique_constraint([:map_system_id, :sig_id])
    |> keep_gate_permanent()
  end

  defp validate_sig_id(changeset) do
    if get_field(changeset, :site_type) == "gate" do
      validate_format(changeset, :sig_id, ~r/^(?:[A-Z]{3}-\d{3}|GATE-\d+)$/)
    else
      validate_format(changeset, :sig_id, ~r/^[A-Z]{3}-\d{3}$/)
    end
  end

  defp keep_gate_permanent(changeset) do
    if get_field(changeset, :site_type) == "gate" do
      changeset
      |> put_change(:life_length, nil)
      |> put_change(:expires_at, nil)
    else
      changeset
    end
  end
end

defmodule Ztripwire.Mapping.SystemActivity do
  use Ecto.Schema
  import Ecto.Changeset

  schema "system_activities" do
    field :solar_system_id, :integer
    field :recorded_at, :utc_datetime
    field :ship_jumps, :integer, default: 0
    field :ship_kills, :integer, default: 0
    field :pod_kills, :integer, default: 0
    field :npc_kills, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  def changeset(activity, attrs) do
    activity
    |> cast(attrs, [
      :solar_system_id,
      :recorded_at,
      :ship_jumps,
      :ship_kills,
      :pod_kills,
      :npc_kills
    ])
    |> validate_required([:solar_system_id, :recorded_at])
    |> unique_constraint([:solar_system_id, :recorded_at])
  end
end

defmodule Ztripwire.Mapping.SystemData do
  import Ecto.Query

  alias Ztripwire.Mapping.MapSystem
  alias Ztripwire.Repo
  alias Ztripwire.WormholeSystems

  @doc "Fills missing class, effect and statics on map systems. Returns the row count."
  def backfill(force? \\ false) when is_boolean(force?) do
    from(s in MapSystem,
      where: s.solar_system_id > 0,
      select: %{
        id: s.id,
        solar_system_id: s.solar_system_id,
        name: s.name,
        sys_class: s.sys_class,
        effect: s.effect,
        statics: s.statics
      }
    )
    |> Repo.all()
    |> Enum.reduce(0, fn row, updated ->
      case changes(row, force?) do
        attrs when map_size(attrs) == 0 ->
          updated

        attrs ->
          Repo.update_all(from(s in MapSystem, where: s.id == ^row.id),
            set: Enum.to_list(attrs)
          )

          updated + 1
      end
    end)
  end

  defp changes(row, force?) do
    row.solar_system_id
    |> WormholeSystems.attrs(row.name)
    |> Enum.reduce(%{}, fn {key, value}, acc ->
      if force? or empty?(Map.get(row, key)) do
        Map.put(acc, key, value)
      else
        acc
      end
    end)
  end

  defp empty?(nil), do: true
  defp empty?(""), do: true
  defp empty?([]), do: true
  defp empty?(_value), do: false
end

defmodule Ztripwire.Mapping.SystemStat do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Mapping.MapSystem

  schema "system_stats" do
    field :jumps, :integer, default: 0
    field :kills, :integer, default: 0
    field :visits, :integer, default: 0
    field :recorded_at, :utc_datetime

    belongs_to :map_system, MapSystem

    timestamps(type: :utc_datetime)
  end

  def changeset(stat, attrs) do
    stat
    |> cast(attrs, [:map_system_id, :jumps, :kills, :visits, :recorded_at])
    |> validate_required([:map_system_id])
    |> unique_constraint(:map_system_id)
  end
end
