defmodule Ztripwire.Masks.MaskCorporation do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Masks.Mask

  schema "mask_corporations" do
    belongs_to :mask, Mask
    field :corporation_id, :integer
    field :name, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(mask_corporation, attrs) do
    mask_corporation
    |> cast(attrs, [:mask_id, :corporation_id, :name])
    |> validate_required([:mask_id, :corporation_id])
    |> unique_constraint([:mask_id, :corporation_id])
  end
end
