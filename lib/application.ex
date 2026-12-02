defmodule Ztripwire.Application do
  use Application

  @impl true
  def start(_type, _args) do
    if Application.get_env(:ztripwire, :environment) == :prod do
      Ztripwire.Release.migrate()
    end

    children = [
      ZtripwireWeb.Telemetry,
      Ztripwire.Repo,
      Ztripwire.Vault,
      {Phoenix.PubSub, name: Ztripwire.PubSub},
      ZtripwireWeb.Endpoint,
      Ztripwire.ESI.TokenCache,
      Ztripwire.ESI.Client,
      Ztripwire.RateLimit,
      Ztripwire.Systems.Catalog,
      Ztripwire.Systems.Gates,
      Ztripwire.Sde.Store,
      Ztripwire.Tracking.Presence,
      Ztripwire.Tracking.PollerSupervisor,
      {Registry, keys: :unique, name: Ztripwire.TrackingRegistry},
      {Task.Supervisor, name: Ztripwire.TaskSupervisor},
      Ztripwire.SyncServer,
      {DNSCluster, query: Application.get_env(:ztripwire, :dns_cluster_query) || :ignore}
    ]

    opts = [strategy: :one_for_one, name: Ztripwire.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    ZtripwireWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
