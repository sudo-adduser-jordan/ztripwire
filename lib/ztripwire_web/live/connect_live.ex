defmodule ZtripwireWeb.ConnectLive do
  use ZtripwireWeb, :live_view

  alias Ztripwire.Tripwire.Client
  alias Ztripwire.Tripwire.Config
  alias Ztripwire.Tripwire.Connection
  alias Ztripwire.Tripwire.Store
  alias Ztripwire.Tripwire.URL

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Remote client")
     |> assign(:policy, Config.summary())
     |> assign(:error, nil)
     |> assign(:connection, nil)
     |> assign(:form, %{"url" => "", "username" => "", "read_only" => "true"})}
  end

  def handle_event("connect", %{"connect" => params}, socket) do
    with {:ok, target} <- URL.parse(params["url"]),
         {:ok, username, password} <- credentials(params),
         {:ok, session} <- Client.login(target, username, password) do
      id = connection_id()

      Phoenix.PubSub.subscribe(Ztripwire.PubSub, Connection.topic(id))

      start_connection(socket, id, target, username, password, session, params)
    else
      {:error, reason} -> {:noreply, assign(socket, :error, message(reason))}
    end
  end

  def handle_event("disconnect", _params, socket) do
    case socket.assigns[:connection] do
      %{id: id} -> Connection.stop(id)
      _connection -> :ok
    end

    {:noreply, socket |> assign(:connection, nil) |> assign(:error, nil)}
  end

  def handle_event("refresh", _params, socket), do: {:noreply, refresh(socket, current(socket))}

  def handle_info({:tripwire_updated, id}, socket), do: {:noreply, refresh(socket, id)}

  def handle_info({:tripwire_failed, _reason}, socket),
    do: {:noreply, refresh(socket, current(socket))}

  def handle_info({:tripwire_session_expired, id}, socket), do: {:noreply, refresh(socket, id)}
  def handle_info(_message, socket), do: {:noreply, socket}

  defp start_connection(socket, id, target, username, password, session, params) do
    opts = [
      id: id,
      target: target,
      username: username,
      password: password,
      session: session,
      read_only: params["read_only"] not in ["false", "0", "off"]
    ]

    case Connection.start(opts) do
      {:ok, _pid} ->
        {:noreply,
         socket
         |> assign(:error, nil)
         |> assign(:form, Map.put(params, "password", ""))
         |> assign(:connection, %{
           id: id,
           status: :connecting,
           character: session.character,
           mask: session.mask,
           masks: [],
           chain: nil
         })}

      {:error, reason} ->
        {:noreply, assign(socket, :error, "Could not start the connection: #{inspect(reason)}")}
    end
  end

  defp refresh(socket, id) when is_binary(id) do
    case socket.assigns[:connection] do
      %{id: ^id} = connection -> assign(socket, :connection, reread(connection, id))
      _connection -> socket
    end
  end

  defp refresh(socket, _id), do: socket

  defp reread(connection, id) do
    %{
      connection
      | status: Connection.status(id),
        character: stored(id, :character) || connection.character,
        mask: stored(id, :mask) || connection.mask,
        masks: Connection.masks(id),
        chain: chain(id)
    }
  end

  defp stored(id, key) do
    case Store.get(id, key) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp chain(id) do
    case Connection.snapshot(id) do
      %{} = snapshot ->
        %{
          signatures: map_size(Map.get(snapshot, "signatures", %{})),
          wormholes: map_size(Map.get(snapshot, "wormholes", %{})),
          comments: length(Map.get(snapshot, "comments", []))
        }

      _snapshot ->
        nil
    end
  end

  defp current(socket) do
    case socket.assigns[:connection] do
      %{id: id} -> id
      _connection -> nil
    end
  end

  defp credentials(params) do
    username = String.trim(to_string(params["username"]))
    password = to_string(params["password"])

    cond do
      username == "" -> {:error, :missing_username}
      password == "" -> {:error, :missing_password}
      true -> {:ok, username, password}
    end
  end

  defp connection_id, do: Base.url_encode64(:crypto.strong_rand_bytes(9), padding: false)

  defp message(:empty), do: "Enter the address of the Tripwire server"
  defp message(:missing_scheme), do: "Start the address with https://"
  defp message(:missing_host), do: "Enter the host of the Tripwire server"
  defp message(:https_required), do: "Plain HTTP is not allowed on this deployment"
  defp message(:unsupported_scheme), do: "Only http and https are supported"
  defp message(:private_address), do: "That address is private or loopback and is refused"
  defp message(:host_not_allowed), do: "This deployment only allows the hosts configured for it"
  defp message(:userinfo_not_allowed), do: "Remove the credentials from the address"
  defp message(:query_not_allowed), do: "Remove the query string from the address"
  defp message(:fragment_not_allowed), do: "Remove the fragment from the address"
  defp message(:missing_username), do: "Enter your Tripwire username"
  defp message(:missing_password), do: "Enter your Tripwire password"
  defp message({:login_failed, detail}), do: to_string(detail)
  defp message(:bad_response), do: "The server did not answer like a Tripwire server"
  defp message(:not_tripwire), do: "That server does not look like Tripwire"
  defp message(:unauthorized), do: "The server refused the sign-in"
  defp message(:session_expired), do: "The session expired, sign in again"
  defp message(:timeout), do: "The server did not answer in time"
  defp message(:unreachable), do: "Could not reach the server"
  defp message(:rate_limited), do: "The server asked us to slow down, try again shortly"
  defp message({:http, status}), do: "The server answered HTTP #{status}"
  defp message(:not_found), do: "That address does not host Tripwire"
  defp message(other), do: "Unexpected answer from the server (#{inspect(other)})"

  defp status_label(:connecting), do: "Connecting"
  defp status_label(:connected), do: "Connected"
  defp status_label(:session_expired), do: "Session expired"
  defp status_label({:failed, reason}), do: "Sign-in failed: #{message(reason)}"
  defp status_label({:error, reason}), do: "Read failed: #{message(reason)}"
  defp status_label(_status), do: "Unknown"

  defp status_class(:connected), do: "text-active-accent"
  defp status_class(_status), do: "opacity-70"

  def render(assigns) do
    ~H"""
    <main class="mx-auto flex min-h-screen max-w-2xl flex-col justify-center gap-6 px-6 py-12">
      <header class="flex flex-col gap-2">
        <h1 class="text-2xl font-semibold">Remote client</h1>
        <p class="text-sm opacity-70">
          Sign in to an existing Tripwire server and use it through this interface.
          This instance keeps no chain of its own while you are connected.
        </p>
      </header>

      <p
        :if={@error}
        id="connect-error"
        class="rounded-lg border border-red-500/40 bg-red-500/10 px-4 py-3 text-sm"
      >
        {@error}
      </p>

      <section :if={is_nil(@connection)} class="settings-card rounded-lg bg-base-200 p-5">
        <h2 class="mb-4 text-sm font-semibold uppercase tracking-wide opacity-70">Sign in</h2>

        <form id="connect-form" phx-submit="connect" class="flex flex-col gap-4" autocomplete="off">
          <label class="settings-label flex flex-col gap-1 text-sm">
            <span class="opacity-70">Server address</span>
            <input
              type="url"
              name="connect[url]"
              value={@form["url"]}
              placeholder="https://map.corp.net"
              class="field-surface rounded px-3 py-2"
              required
              autofocus
            />
          </label>

          <div class="grid gap-4 sm:grid-cols-2">
            <label class="settings-label flex flex-col gap-1 text-sm">
              <span class="opacity-70">Username</span>
              <input
                type="text"
                name="connect[username]"
                value={@form["username"]}
                class="field-surface rounded px-3 py-2"
                required
              />
            </label>

            <label class="settings-label flex flex-col gap-1 text-sm">
              <span class="opacity-70">Password</span>
              <input
                type="password"
                name="connect[password]"
                class="field-surface rounded px-3 py-2"
                required
              />
            </label>
          </div>

          <label class="settings-label flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              name="connect[read_only]"
              value="true"
              checked={@form["read_only"] == "true"}
              class="toggle toggle-primary"
            />
            <span class="opacity-70">Read-only, never write to the server</span>
          </label>

          <button type="submit" class="rounded bg-base-300 px-4 py-2 text-sm font-semibold">
            Connect
          </button>
        </form>
      </section>

      <section :if={@connection} class="settings-card rounded-lg bg-base-200 p-5">
        <div class="mb-3 flex items-center justify-between gap-3">
          <h2 class="text-sm font-semibold uppercase tracking-wide opacity-70">Connection</h2>
          <div class="flex gap-2">
            <button
              type="button"
              id="connect-refresh"
              phx-click="refresh"
              class="rounded bg-base-300 px-3 py-1 text-xs"
            >
              Refresh
            </button>
            <button
              type="button"
              id="connect-disconnect"
              phx-click="disconnect"
              class="rounded bg-base-300 px-3 py-1 text-xs"
            >
              Disconnect
            </button>
          </div>
        </div>

        <dl class="grid grid-cols-[auto_1fr] gap-x-6 gap-y-2 text-sm">
          <dt class="opacity-70">Status</dt>
          <dd id="connect-status" class={status_class(@connection.status)}>
            {status_label(@connection.status)}
          </dd>

          <dt class="opacity-70">Character</dt>
          <dd>{character_label(@connection.character)}</dd>

          <dt class="opacity-70">Mask</dt>
          <dd>{@connection.mask || "none"}</dd>

          <dt class="opacity-70">Masks available</dt>
          <dd>{mask_count(@connection.masks)}</dd>

          <dt class="opacity-70">Chain</dt>
          <dd id="connect-chain">{chain_label(@connection.chain)}</dd>
        </dl>

        <p class="mt-4 text-xs opacity-60">
          Rendering a remote chain in the dashboard is not built yet. This page proves the
          sign-in, the mask list and the chain read work against a live server.
        </p>
      </section>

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

      <a href="/" class="text-sm text-site-link">Back to the landing page</a>
    </main>
    """
  end

  defp character_label(nil), do: "unknown"

  defp character_label(%{name: name, corporation_name: corporation}),
    do: "#{name} (#{corporation})"

  defp mask_count([]), do: "none yet"
  defp mask_count(masks) when is_list(masks), do: length(masks)

  defp chain_label(nil), do: "not read yet"

  defp chain_label(%{signatures: signatures, wormholes: wormholes, comments: comments}) do
    "#{signatures} signatures, #{wormholes} wormholes, #{comments} notes"
  end

  defp allowed_hosts_label([]), do: "any public host"
  defp allowed_hosts_label(hosts), do: Enum.join(hosts, ", ")
end
