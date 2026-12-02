defmodule Ztripwire.Repo.Upsert do
  @moduledoc false

  def conflict_options(on_conflict, conflict_target) do
    if mysql?() do
      [on_conflict: on_conflict]
    else
      [on_conflict: on_conflict, conflict_target: conflict_target]
    end
  end

  defp mysql? do
    Application.get_env(:ztripwire, :db_backend) == :mysql
  end
end
