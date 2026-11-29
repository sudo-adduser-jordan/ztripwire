defmodule ZtripwireWeb.Plugs.RateLimit do
  import Plug.Conn

  alias ZtripwireWeb.Plugs.WideEvent

  @default_limit 60
  @default_window 60_000

  def init(opts), do: opts

  def call(conn, opts) do
    bucket = Keyword.fetch!(opts, :bucket)
    limit = Keyword.get(opts, :limit, @default_limit)
    window = Keyword.get(opts, :window_ms, @default_window)

    case Ztripwire.RateLimit.hit(bucket, client_key(conn), limit, window) do
      {:ok, remaining} ->
        WideEvent.put(conn, rate_limit: fields(bucket, limit, window, remaining))

      {:error, retry_after_ms} ->
        conn
        |> WideEvent.put(
          rate_limit:
            fields(bucket, limit, window, 0)
            |> Map.merge(%{
              rejected: true,
              retry_after_ms: retry_after_ms
            })
        )
        |> reject(retry_after_ms, Keyword.get(opts, :mode, :api))
    end
  end

  defp fields(bucket, limit, window, remaining) do
    %{
      bucket: bucket,
      limit: limit,
      window_ms: window,
      remaining: remaining,
      rejected: false
    }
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
