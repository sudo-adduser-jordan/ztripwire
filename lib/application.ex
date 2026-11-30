defmodule Ztripwire.Application do
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      ZtripwireWeb.Telemetry,
      Ztripwire.Repo,
      Ztripwire.Vault,
      Ztripwire.ESI.TokenCache,
      Ztripwire.ESI.Client,
      Ztripwire.RateLimit,
      Ztripwire.Systems.Catalog,
      Ztripwire.Systems.Gates,
      {Phoenix.PubSub, name: Ztripwire.PubSub},
      Ztripwire.Tracking.Presence,
      Ztripwire.Tracking.PollerSupervisor,
      {Registry, keys: :unique, name: Ztripwire.TrackingRegistry},
      {Task.Supervisor, name: Ztripwire.TaskSupervisor},
      Ztripwire.SyncServer
    ]

    children =
      children ++
        client_children() ++
        [
          {DNSCluster, query: Application.get_env(:ztripwire, :dns_cluster_query) || :ignore},
          ZtripwireWeb.Endpoint
        ]

    opts = [strategy: :one_for_one, name: Ztripwire.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp client_children do
    if Ztripwire.Tripwire.Config.enabled?() do
      [Ztripwire.Tripwire.Supervisor]
    else
      []
    end
  end

  @impl true
  def config_change(changed, _new, removed) do
    ZtripwireWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
