defmodule ZtripwireWeb.Plugs.ClientIp do
  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    case forwarded_ip(conn) do
      nil -> conn
      ip -> %{conn | remote_ip: ip} |> put_private(:ip_source, "proxy")
    end
  end

  defp forwarded_ip(conn) do
    if trust_proxy?() do
      conn
      |> header_ip("x-forwarded-for")
      |> case do
        nil -> header_ip(conn, "x-real-ip")
        ip -> ip
      end
    end
  end

  defp header_ip(conn, header) do
    conn
    |> get_req_header(header)
    |> Enum.flat_map(&String.split(&1, ","))
    |> List.last()
    |> parse_ip()
  end

  defp parse_ip(nil), do: nil

  defp parse_ip(value) do
    case value |> String.trim() |> String.to_charlist() |> :inet.parse_address() do
      {:ok, ip} -> ip
      {:error, _reason} -> nil
    end
  end

  defp trust_proxy? do
    System.get_env("ZTRIPWIRE_TRUST_PROXY") in ["1", "true", "yes"]
  end
end
