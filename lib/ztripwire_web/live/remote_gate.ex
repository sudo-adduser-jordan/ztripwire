defmodule ZtripwireWeb.Live.RemoteGate do
  import Phoenix.LiveView, only: [redirect: 2]

  alias Ztripwire.Tripwire.Config

  def on_mount(:default, _params, _session, socket) do
    if Config.enabled?() do
      {:cont, socket}
    else
      {:halt, redirect(socket, to: "/")}
    end
  end
end
