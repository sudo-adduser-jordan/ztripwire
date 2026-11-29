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
