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
