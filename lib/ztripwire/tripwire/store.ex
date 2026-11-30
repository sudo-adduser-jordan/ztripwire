defmodule Ztripwire.Tripwire.Store do
  @table :ztripwire_tripwire

  def create do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    end

    :ok
  end

  def put(id, key, value) do
    :ets.insert(@table, {{id, key}, value})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def get(id, key) do
    case :ets.lookup(@table, {id, key}) do
      [{_key, value}] -> {:ok, value}
      [] -> :error
    end
  rescue
    ArgumentError -> :error
  end

  def delete(id) do
    :ets.match_delete(@table, {{id, :_}, :_})
    :ok
  rescue
    ArgumentError -> :ok
  end
end
