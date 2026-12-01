defmodule ZtripwireWeb.Telemetry do
  use Supervisor
  import Telemetry.Metrics

  def start_link(arg) do
    Supervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @impl true
  def init(_arg) do
    ZtripwireWeb.ErrorLog.attach()

    Supervisor.init([], strategy: :one_for_one)
  end

  def metrics do
    [
      summary("phoenix.endpoint.start.system_time",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.endpoint.stop.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.start.system_time",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.exception.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.stop.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),
      summary("phoenix.socket_connected.duration",
        unit: {:native, :millisecond}
      ),
      sum("phoenix.socket_drain.count"),
      summary("phoenix.channel_joined.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.channel_handled_in.duration",
        tags: [:event],
        unit: {:native, :millisecond}
      ),
      summary("ztripwire.repo.query.total_time",
        unit: {:native, :millisecond},
        description: "The sum of the other measurements"
      ),
      summary("ztripwire.repo.query.decode_time",
        unit: {:native, :millisecond},
        description: "The time spent decoding the data received from the database"
      ),
      summary("ztripwire.repo.query.query_time",
        unit: {:native, :millisecond},
        description: "The time spent executing the query"
      ),
      summary("ztripwire.repo.query.queue_time",
        unit: {:native, :millisecond},
        description: "The time spent waiting for a database connection"
      ),
      summary("ztripwire.repo.query.idle_time",
        unit: {:native, :millisecond},
        description:
          "The time the connection spent waiting before being checked out for the query"
      ),
      counter("ztripwire.esi.budget.request.count",
        tags: [:source, :outcome, :group],
        description: "ESI requests by source and outcome"
      ),
      counter("ztripwire.esi.budget.quota_exceeded.count",
        tags: [:source],
        description: "Per-source quota rejections"
      ),
      counter("ztripwire.esi.budget.blocked_group.count",
        tags: [:source, :group],
        description: "Rate-limit group blocks"
      ),
      counter("ztripwire.esi.budget.blocked_path.count", tags: [:source]),
      counter("ztripwire.esi.budget.blocked_global.count"),
      counter("ztripwire.esi.budget.group_reserved.count",
        tags: [:source, :group],
        description: "Group requests held back to protect pollers"
      ),
      counter("ztripwire.esi.budget.error_limit.count"),
      summary("ztripwire.esi.budget.request.duration",
        unit: {:native, :millisecond},
        tags: [:source, :outcome]
      ),
      summary("vm.memory.total", unit: {:byte, :kilobyte}),
      summary("vm.total_run_queue_lengths.total"),
      summary("vm.total_run_queue_lengths.cpu"),
      summary("vm.total_run_queue_lengths.io")
    ]
  end
end
