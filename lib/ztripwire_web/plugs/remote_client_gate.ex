defmodule ZtripwireWeb.Plugs.RemoteClientGate do
  import Plug.Conn

  alias Ztripwire.Tripwire.Config

  def init(opts), do: opts

  def call(conn, _opts) do
    if Config.enabled?() do
      conn
    else
      conn
      |> send_resp(404, "")
      |> halt()
    end
  end
end
