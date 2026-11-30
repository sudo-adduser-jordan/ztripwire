defmodule Ztripwire.Tripwire.URL do
  import Bitwise

  alias Ztripwire.Tripwire.Config

  @http_ports %{"http" => 80, "https" => 443}

  def parse(raw) when is_binary(raw) do
    uri = URI.parse(String.trim(raw))

    cond do
      String.trim(raw) == "" -> {:error, :empty}
      uri.scheme == nil -> {:error, :missing_scheme}
      uri.host in [nil, ""] -> {:error, :missing_host}
      uri.userinfo != nil -> {:error, :userinfo_not_allowed}
      uri.query != nil -> {:error, :query_not_allowed}
      uri.fragment != nil -> {:error, :fragment_not_allowed}
      true -> build(uri)
    end
  end

  def parse(_value), do: {:error, :invalid}

  defp build(uri) do
    scheme = String.downcase(uri.scheme)
    host = String.downcase(uri.host)
    path = prefix(uri.path)

    with :ok <- check_scheme(scheme),
         :ok <- check_host(host) do
      port = uri.port || Map.fetch!(@http_ports, scheme)

      {:ok,
       %{
         scheme: scheme,
         host: host,
         port: port,
         path: path,
         base: base(scheme, host, port, path)
       }}
    end
  end

  defp check_scheme(scheme) do
    cond do
      scheme not in ["http", "https"] -> {:error, :unsupported_scheme}
      scheme == "http" and not Config.allow_http?() -> {:error, :https_required}
      true -> :ok
    end
  end

  defp check_host(host) do
    allowed = Config.allowed_hosts()

    cond do
      allowed != [] and host in allowed -> :ok
      allowed != [] -> {:error, :host_not_allowed}
      private_address?(host) -> {:error, :private_address}
      true -> :ok
    end
  end

  defp private_address?(host) do
    case :inet.parse_address(String.to_charlist(host)) do
      {:ok, address} -> private?(address)
      {:error, _reason} -> false
    end
  end

  defp private?({a, b, c, _d}), do: private_ipv4?(a, b, c)

  defp private?({0, 0, 0, 0, 0, 0, 0, 0}), do: true
  defp private?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp private?({0, 0, 0, 0, 0, 0xFFFF, high, low}), do: mapped_private?(high, low)
  defp private?({a, _b, _c, _d, _e, _f, _g, _h}) when a in 0xFC00..0xFDFF, do: true
  defp private?({a, _b, _c, _d, _e, _f, _g, _h}) when a in 0xFE80..0xFEBF, do: true
  defp private?(_address), do: false

  defp mapped_private?(high, low) do
    private_ipv4?(high >>> 8 &&& 0xFF, high &&& 0xFF, low >>> 8 &&& 0xFF)
  end

  defp private_ipv4?(0, _b, _c), do: true
  defp private_ipv4?(10, _b, _c), do: true
  defp private_ipv4?(127, _b, _c), do: true
  defp private_ipv4?(169, 254, _c), do: true
  defp private_ipv4?(172, b, _c) when b in 16..31, do: true
  defp private_ipv4?(192, 168, _c), do: true
  defp private_ipv4?(192, 0, 0), do: true
  defp private_ipv4?(198, b, _c) when b in 18..19, do: true
  defp private_ipv4?(100, b, _c) when b in 64..127, do: true
  defp private_ipv4?(a, _b, _c) when a >= 224, do: true
  defp private_ipv4?(_a, _b, _c), do: false

  defp prefix(nil), do: ""

  defp prefix(path) when is_binary(path), do: String.trim_trailing(path, "/")

  defp base(scheme, host, port, path) do
    host = if String.contains?(host, ":"), do: "[#{host}]", else: host
    port = if port == Map.fetch!(@http_ports, scheme), do: "", else: ":#{port}"
    "#{scheme}://#{host}#{port}#{path}"
  end
end
