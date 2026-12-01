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
    if trust_proxy?(conn) do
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

  defp trust_proxy?(%{remote_ip: ip}), do: trusted_peer?(ip)

  defp trusted_peer?({127, _, _, _}), do: true
  defp trusted_peer?({10, _, _, _}), do: true
  defp trusted_peer?({172, second, _, _}) when second in 16..31, do: true
  defp trusted_peer?({192, 168, _, _}), do: true
  defp trusted_peer?({169, 254, _, _}), do: true
  defp trusted_peer?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp trusted_peer?({0, 0, 0, 0, 0, 0, 0, 0}), do: true

  defp trusted_peer?({0, 0, 0, 0, 0, 0xFFFF, a, b}) do
    <<x, y, z, w>> = <<a::16, b::16>>
    trusted_peer?({x, y, z, w})
  end

  defp trusted_peer?({first, _, _, _, _, _, _, _}) when first in 0xFC00..0xFDFF, do: true
  defp trusted_peer?({first, _, _, _, _, _, _, _}) when first in 0xFE80..0xFEBF, do: true
  defp trusted_peer?(_ip), do: false
end
