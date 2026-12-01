defmodule Ztripwire.Repo.Migrations.MakeGateSignaturesPermanent do
  use Ecto.Migration

  def up do
    execute(
      "UPDATE signatures SET life_length = NULL, expires_at = NULL WHERE site_type = 'gate'"
    )
  end

  def down do
    :ok
  end
end
