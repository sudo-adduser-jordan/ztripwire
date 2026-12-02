defmodule Ztripwire.Accounts.User do
  use Ecto.Schema

  @type t :: %__MODULE__{
          id: integer() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "users" do
    timestamps(type: :utc_datetime)
  end
end

defmodule Ztripwire.Accounts.Character do
  use Ecto.Schema
  import Ecto.Changeset

  alias Ztripwire.EctoTypes.EncryptedBinary

  @type t :: %__MODULE__{
          id: integer() | nil,
          eve_id: integer() | nil,
          name: String.t() | nil,
          user_id: integer() | nil,
          corporation_id: integer() | nil,
          corporation_name: String.t() | nil,
          alliance_id: integer() | nil,
          alliance_name: String.t() | nil,
          scopes: [String.t()],
          refresh_token: binary() | nil,
          owner_hash: String.t() | nil,
          last_login_at: DateTime.t() | nil,
          is_admin: boolean(),
          ship_on_chain: boolean(),
          character_on_chain: boolean(),
          automapper: boolean(),
          tracked: boolean(),
          signatures_added: integer() | nil,
          signatures_updated: integer() | nil,
          signatures_deleted: integer() | nil,
          wormholes_added: integer() | nil,
          wormholes_updated: integer() | nil,
          wormholes_deleted: integer() | nil,
          comments_added: integer() | nil,
          comments_updated: integer() | nil,
          comments_deleted: integer() | nil,
          systems_visited: integer() | nil,
          login_count: integer() | nil,
          inserted_at: DateTime.t() | nil,
          updated_at: DateTime.t() | nil
        }

  schema "characters" do
    field :eve_id, :integer
    field :name, :string
    field :user_id, :integer
    field :corporation_id, :integer
    field :corporation_name, :string
    field :alliance_id, :integer
    field :alliance_name, :string
    field :scopes, Ztripwire.EctoTypes.List, inner: :string, default: []
    field :refresh_token, EncryptedBinary
    field :owner_hash, :string
    field :last_login_at, :utc_datetime
    field :is_admin, :boolean, default: false
    field :ship_on_chain, :boolean, default: true
    field :character_on_chain, :boolean, default: true
    field :automapper, :boolean, default: true
    field :tracked, :boolean, default: true
    field :signatures_added, :integer, default: 0
    field :signatures_updated, :integer, default: 0
    field :signatures_deleted, :integer, default: 0
    field :wormholes_added, :integer, default: 0
    field :wormholes_updated, :integer, default: 0
    field :wormholes_deleted, :integer, default: 0
    field :comments_added, :integer, default: 0
    field :comments_updated, :integer, default: 0
    field :comments_deleted, :integer, default: 0
    field :systems_visited, :integer, default: 0
    field :login_count, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  def changeset(character, attrs) do
    character
    |> cast(attrs, [
      :eve_id,
      :name,
      :user_id,
      :corporation_id,
      :corporation_name,
      :alliance_id,
      :alliance_name,
      :scopes,
      :refresh_token,
      :owner_hash,
      :last_login_at,
      :is_admin,
      :ship_on_chain,
      :character_on_chain,
      :automapper,
      :tracked
    ])
    |> validate_required([:eve_id, :name])
    |> unique_constraint(:eve_id)
  end
end

defmodule Ztripwire.Accounts.Branding do
  use Ecto.Schema
  import Ecto.Changeset

  schema "branding" do
    field :corporation_id, :integer
    field :name, :string

    timestamps(type: :utc_datetime)
  end

  def changeset(branding, attrs) do
    branding
    |> cast(attrs, [:corporation_id, :name])
  end
end
