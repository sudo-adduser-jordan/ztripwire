defmodule Ztripwire.Repo.Migrations.ResetTrackedCharacters do
  use Ecto.Migration

  # Tracking used to be single-select, so every character except one was
  # persisted with tracked = false. Tracking is now a per-character map
  # visibility flag, so restore the default for characters hidden by that rule.
  def up do
    execute("UPDATE characters SET tracked = 1 WHERE tracked = 0")
  end

  def down do
    :ok
  end
end
