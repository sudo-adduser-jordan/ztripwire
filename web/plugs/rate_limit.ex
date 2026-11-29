defmodule ZtripwireWeb.Plugs.RateLimit do
  import Plug.Conn

  @default_limit 60
  @default_window 60_000

  def init(opts), do: opts

  def call(conn, opts) do
    bucket = Keyword.fetch!(opts, :bucket)
    limit = Keyword.get(opts, :limit, @default_limit)
    window = Keyword.get(opts, :window_ms, @default_window)

    case Ztripwire.RateLimit.hit(bucket, client_key(conn), limit, window) do
      {:ok, _remaining} -> conn
      {:error, retry_after_ms} -> reject(conn, retry_after_ms, Keyword.get(opts, :mode, :api))
    end
  end

  defp reject(conn, retry_after_ms, :api) do
    conn
    |> put_retry_after(retry_after_ms)
    |> put_resp_content_type("application/json")
    |> send_resp(429, ~s({"error":"too many requests"}))
    |> halt()
  end

  defp reject(conn, retry_after_ms, :browser) do
    conn
    |> put_retry_after(retry_after_ms)
    |> Phoenix.Controller.put_flash(:error, "Too many requests, try again in a moment")
    |> Phoenix.Controller.redirect(to: "/")
    |> halt()
  end

  defp put_retry_after(conn, retry_after_ms) do
    put_resp_header(conn, "retry-after", Integer.to_string(max(div(retry_after_ms, 1000), 1)))
  end

  defp client_key(conn) do
    case conn.remote_ip do
      nil -> "unknown"
      ip -> ip |> :inet.ntoa() |> to_string()
    end
  end
end
