defmodule ZtripwireWeb.ConnectLive do
  use ZtripwireWeb, :live_view

  alias Ztripwire.Tripwire.Config

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Remote client")
     |> assign(:policy, Config.summary())}
  end

  def render(assigns) do
    ~H"""
    <main class="mx-auto flex min-h-screen max-w-2xl flex-col justify-center gap-6 px-6 py-12">
      <header class="flex flex-col gap-2">
        <h1 class="text-2xl font-semibold">Remote client</h1>
        <p class="text-sm opacity-70">
          This instance can act as a front end for an existing Tripwire server instead of its own chain.
          The feature is experimental and off unless <code>ZTRIPWIRE_CLIENT=1</code> is set.
        </p>
      </header>

      <section class="settings-card rounded-lg bg-base-200 p-5">
        <h2 class="mb-3 text-sm font-semibold uppercase tracking-wide opacity-70">
          Effective policy
        </h2>

        <dl class="grid grid-cols-[auto_1fr] gap-x-6 gap-y-2 text-sm">
          <dt class="opacity-70">Enabled</dt>
          <dd>{if @policy.enabled, do: "yes", else: "no"}</dd>

          <dt class="opacity-70">Allowed hosts</dt>
          <dd>{allowed_hosts_label(@policy.allowed_hosts)}</dd>

          <dt class="opacity-70">Plain HTTP</dt>
          <dd>{if @policy.allow_http, do: "allowed", else: "refused"}</dd>

          <dt class="opacity-70">Poll interval</dt>
          <dd>{@policy.poll_ms} ms</dd>

          <dt class="opacity-70">Writes</dt>
          <dd>{if @policy.read_only, do: "read-only", else: "enabled"}</dd>
        </dl>
      </section>

      <p class="text-sm opacity-70">
        Connecting to a server is not wired up yet. This page reports the policy the
        deployment will enforce once the transport lands.
      </p>

      <a href="/" class="text-sm text-site-link">Back to the landing page</a>
    </main>
    """
  end

  defp allowed_hosts_label([]), do: "any public host"
  defp allowed_hosts_label(hosts), do: Enum.join(hosts, ", ")
end
