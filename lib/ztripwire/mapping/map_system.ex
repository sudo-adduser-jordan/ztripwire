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
    field :statics, {:array, :string}, default: []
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
