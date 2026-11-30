defmodule Ztripwire.Tripwire.Supervisor do
  use Supervisor

  def start_link(opts \\ []) do
    Supervisor.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    Ztripwire.Tripwire.Store.create()

    children = [
      {Registry, keys: :unique, name: Ztripwire.Tripwire.Registry},
      {DynamicSupervisor, name: Ztripwire.Tripwire.ConnectionSupervisor, strategy: :one_for_one}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
