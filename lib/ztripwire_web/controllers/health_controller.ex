defmodule ZtripwireWeb.HealthController do
  use ZtripwireWeb, :controller

  def index(conn, _params) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> json(%{status: "ok"})
  end
end
