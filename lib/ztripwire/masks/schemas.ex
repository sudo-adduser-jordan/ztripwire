defmodule Ztripwire.Masks.Mask do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Mapping.Map, as: ChainMap
  alias Ztripwire.Masks.{MaskCorporation, MaskMembership}

  @kinds ~w(personal public custom corporation alliance demo)

  schema "masks" do
    field :name, :string
    field :kind, :string, default: "personal"
    field :eve_group_id, :integer
    field :owner_type, :string
    field :eve_owner_id, :integer

    belongs_to :owner_character, Character, foreign_key: :owner_character_id
    belongs_to :owner_user, Ztripwire.Accounts.User, foreign_key: :owner_user_id
    has_many :memberships, MaskMembership, on_delete: :delete_all
    has_many :corporations, MaskCorporation, on_delete: :delete_all
    has_many :maps, ChainMap, on_delete: :delete_all

    timestamps(type: :utc_datetime)
  end

  def changeset(mask, attrs) do
    mask
    |> cast(attrs, [
      :name,
      :kind,
      :eve_group_id,
      :owner_character_id,
      :owner_user_id,
      :owner_type,
      :eve_owner_id
    ])
    |> validate_required([:name])
    |> validate_inclusion(:kind, @kinds)
  end
end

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

defmodule Ztripwire.Masks.MaskMembership do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.Accounts.Character
  alias Ztripwire.Masks.Mask

  schema "mask_memberships" do
    belongs_to :mask, Mask
    belongs_to :character, Character

    timestamps(type: :utc_datetime)
  end

  def changeset(membership, attrs) do
    membership
    |> cast(attrs, [:mask_id, :character_id])
    |> validate_required([:mask_id, :character_id])
    |> unique_constraint([:mask_id, :character_id])
  end
end
