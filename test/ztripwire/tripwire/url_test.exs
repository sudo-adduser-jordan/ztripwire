defmodule Ztripwire.Tripwire.URLTest do
  use ExUnit.Case, async: false

  alias Ztripwire.Tripwire.URL

  @defaults [
    enabled: true,
    allowed_hosts: [],
    allow_http: false,
    poll_ms: 3_000,
    read_only: true
  ]

  setup do
    previous = Application.get_env(:ztripwire, :client)
    Application.put_env(:ztripwire, :client, @defaults)

    on_exit(fn ->
      if previous do
        Application.put_env(:ztripwire, :client, previous)
      else
        Application.delete_env(:ztripwire, :client)
      end
    end)

    :ok
  end

  defp configure(attrs) do
    Application.put_env(:ztripwire, :client, Keyword.merge(@defaults, attrs))
  end

  test "accepts a bare https instance and drops the default port" do
    assert {:ok, target} = URL.parse("https://map.corp.net")

    assert target.scheme == "https"
    assert target.host == "map.corp.net"
    assert target.port == 443
    assert target.path == ""
    assert target.base == "https://map.corp.net"
  end

  test "trims whitespace, trailing slashes and lowercases the host" do
    assert {:ok, target} = URL.parse("  https://Map.Corp.Net/  ")

    assert target.host == "map.corp.net"
    assert target.base == "https://map.corp.net"
  end

  test "keeps a non-default port and a path prefix" do
    assert {:ok, target} = URL.parse("https://corp.net:8443/tripwire/")

    assert target.port == 8443
    assert target.path == "/tripwire"
    assert target.base == "https://corp.net:8443/tripwire"
  end

  test "brackets an IPv6 literal in the base url" do
    configure(allowed_hosts: ["2606:4700::1"])

    assert {:ok, target} = URL.parse("https://[2606:4700::1]")
    assert target.base == "https://[2606:4700::1]"
  end

  test "refuses an empty value" do
    assert {:error, :empty} = URL.parse("   ")
    assert {:error, :invalid} = URL.parse(nil)
  end

  test "refuses a value without a scheme" do
    assert {:error, :missing_scheme} = URL.parse("map.corp.net")
  end

  test "refuses a scheme other than http and https" do
    assert {:error, :unsupported_scheme} = URL.parse("ftp://map.corp.net")
  end

  test "refuses plain http unless the deployment allows it" do
    assert {:error, :https_required} = URL.parse("http://map.corp.net")

    configure(allow_http: true)
    assert {:ok, target} = URL.parse("http://map.corp.net")
    assert target.port == 80
    assert target.base == "http://map.corp.net"
  end

  test "refuses credentials in the url" do
    assert {:error, :userinfo_not_allowed} = URL.parse("https://user:pass@map.corp.net")
  end

  test "refuses a query string or fragment" do
    assert {:error, :query_not_allowed} = URL.parse("https://map.corp.net/?a=1")
    assert {:error, :fragment_not_allowed} = URL.parse("https://map.corp.net/#top")
  end

  test "refuses loopback, private, link-local and reserved IPv4" do
    for host <- ~w(127.0.0.1 10.1.2.3 172.16.0.9 172.31.255.1 192.168.1.10
                   169.254.169.254 100.64.0.1 198.18.0.1 224.0.0.1 255.255.255.255) do
      assert {:error, :private_address} = URL.parse("https://#{host}"),
             "#{host} should be refused"
    end
  end

  test "refuses loopback and private IPv6" do
    for host <- ~w([::1] [::] [fd00::1] [fe80::1] [::ffff:192.168.1.10]) do
      assert {:error, :private_address} = URL.parse("https://#{host}"),
             "#{host} should be refused"
    end
  end

  test "allows a public IPv4 literal" do
    assert {:ok, %{host: "8.8.8.8"}} = URL.parse("https://8.8.8.8")
  end

  test "an allowlist entry bypasses the private address check" do
    configure(allowed_hosts: ["192.168.1.10"])

    assert {:ok, target} = URL.parse("https://192.168.1.10")
    assert target.host == "192.168.1.10"
  end

  test "an allowlist restricts every other host" do
    configure(allowed_hosts: ["map.corp.net"])

    assert {:ok, _target} = URL.parse("https://map.corp.net")
    assert {:error, :host_not_allowed} = URL.parse("https://other.corp.net")
    assert {:error, :host_not_allowed} = URL.parse("https://192.168.1.10")
  end

  test "allowlist matching is case insensitive and ignores blank entries" do
    configure(allowed_hosts: [" Map.Corp.Net ", ""])

    assert {:ok, _target} = URL.parse("https://map.corp.net")
  end
end
