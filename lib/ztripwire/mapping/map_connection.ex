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
