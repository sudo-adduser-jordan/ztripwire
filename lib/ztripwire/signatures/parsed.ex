defmodule Ztripwire.Signatures.Parsed do
  defstruct [
    :sig_id,
    :kind,
    :name,
    :wormhole_type,
    :category,
    :leads_to,
    :system_name,
    :life_length,
    :inserted_at,
    :expires_at,
    :mass_status,
    :time_status,
    :source
  ]

  @type category :: :combat | :data | :relic | :gas | :ore | :wormhole | :gate | :unknown
  @type kind :: :anomaly | :signature

  @type t :: %__MODULE__{
          sig_id: String.t(),
          kind: kind(),
          name: String.t() | nil,
          wormhole_type: String.t() | nil,
          category: category(),
          leads_to: String.t() | nil,
          system_name: String.t() | nil,
          life_length: integer() | nil,
          inserted_at: NaiveDateTime.t() | nil,
          expires_at: NaiveDateTime.t() | nil,
          mass_status: String.t() | nil,
          time_status: String.t() | nil,
          source: :tripwire | nil
        }
end
