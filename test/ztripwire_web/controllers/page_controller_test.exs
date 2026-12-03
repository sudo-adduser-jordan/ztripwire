defmodule ZtripwireWeb.PageControllerTest do
  use ZtripwireWeb.ConnCase, async: false

  test "GET / shows the landing page in demo mode without an SSO button", %{conn: conn} do
    with_env(
      %{
        "EVESSO_CLIENT_ID" => nil,
        "EVESSO_SECRET_KEY" => nil,
        "EVESSO_CLIENT_SECRET" => nil
      },
      fn ->
        conn = get(conn, ~p"/")
        html = html_response(conn, 200)

        assert html =~ "The modern wormhole mapping tool"
        refute html =~ ~s|aria-disabled="true"|
        refute html =~ "eve-sso-login"
        refute html =~ ~s|href="/auth/evesso"|
        assert html =~ ~s|href="/Jita"|
        assert html =~ "Demo"
        assert html =~ ~r|href="/Jita"[^>]*data-autofocus|
        assert length(Regex.scan(~r/data-autofocus/, html)) == 1
        assert html =~ ~s|data-theme-lock="true"|
      end
    )
  end

  test "GET / defers the decorative hero video and declares its color scheme", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)

    assert html =~ ~s|<meta name="color-scheme" content="light dark"|
    assert html =~ ~s|fetchpriority="high"|
    assert html =~ ~s|<source data-src="/images/FracturedSkies-WH.webm"|
    refute html =~ ~s|<source src="/images/FracturedSkies-WH.webm"|
    assert html =~ ~s|preload="none"|
  end

  test "GET / shows the landing page when SSO credentials are configured", %{conn: conn} do
    with_env(
      %{
        "EVESSO_CLIENT_ID" => "client-id",
        "EVESSO_CLIENT_SECRET" => "client-secret"
      },
      fn ->
        conn = get(conn, ~p"/")
        html = html_response(conn, 200)

        assert html =~ "The modern wormhole mapping tool"
        assert html =~ ~s|href="/auth/evesso"|
        assert html =~ "eve-sso-login"
        refute html =~ ~s|aria-disabled="true"|
        assert html =~ ~s|href="/Jita"|
        assert html =~ "Demo"
        assert html =~ ~r|href="/auth/evesso"[^>]*data-autofocus|
        assert length(Regex.scan(~r/data-autofocus/, html)) == 1
        assert html =~ ~s|data-theme-lock="true"|
      end
    )
  end

  test "GET / renders the selected corporation branding", %{conn: conn} do
    {:ok, _} =
      Ztripwire.Accounts.set_branding(%{corporation_id: 98_000_501, name: "Landing Corp"})

    with_env(
      %{
        "EVESSO_CLIENT_ID" => "client-id",
        "EVESSO_SECRET_KEY" => "secret-key",
        "EVESSO_CLIENT_SECRET" => "client-secret"
      },
      fn ->
        html = conn |> get(~p"/") |> html_response(200)

        assert html =~ "Landing Corp"
        assert html =~ "https://images.evetech.net/corporations/98000501/logo?size=64"
        assert html =~ ~r|<title[^>]*>\s*Landing Corp\s*</title>|
      end
    )
  end

  test "GET / redirects a logged-in character to the dashboard", %{conn: conn} do
    {:ok, character} =
      Ztripwire.Accounts.upsert_character(%{eve_id: 77_100, name: "Landing Pilot"})

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => character.eve_id, "name" => character.name}
      })
      |> get(~p"/")

    assert redirected_to(conn) == "/dashboard"
  end

  test "GET / renders the landing page when the session character is gone", %{conn: conn} do
    conn =
      conn
      |> Plug.Test.init_test_session(%{"current_user" => %{"id" => 999_999, "name" => "Ghost"}})
      |> get(~p"/")

    html = html_response(conn, 200)
    assert html =~ "The modern wormhole mapping tool"
    assert html =~ ~s|href="/Jita"|
    assert html =~ ~s|data-theme-lock="true"|
  end

  test "GET / sets a CSP whose nonce matches the inline theme script", %{conn: conn} do
    conn = get(conn, ~p"/")

    [csp] = get_resp_header(conn, "content-security-policy")
    assert [_full, nonce] = Regex.run(~r/'nonce-([^']+)'/, csp)
    assert csp =~ "object-src 'none'"
    assert csp =~ "frame-ancestors 'none'"
    assert csp =~ "connect-src ws://www.example.com:80 'self'"
    assert csp =~ "img-src 'self' data: https://images.evetech.net"
    assert csp =~ "media-src 'self'"
    refute csp =~ "ws: wss:"
    refute csp =~ "unsafe-eval"

    assert get_resp_header(conn, "cross-origin-opener-policy") == ["same-origin"]
    assert get_resp_header(conn, "x-frame-options") == ["DENY"]
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "x-permitted-cross-domain-policies") == ["none"]

    assert get_resp_header(conn, "referrer-policy") == ["strict-origin-when-cross-origin"]

    assert get_resp_header(conn, "permissions-policy") == [
             "camera=(), microphone=(), geolocation=()"
           ]

    html = html_response(conn, 200)
    assert html =~ ~s|nonce="#{nonce}"|
  end

  test "rejects oversized request bodies", %{conn: conn} do
    body = String.duplicate("a", 1_000_001)

    assert_raise Plug.Parsers.RequestTooLargeError, fn ->
      conn
      |> put_req_header("content-type", "application/x-www-form-urlencoded")
      |> post("/", body)
    end
  end

  defp with_env(vars, fun) do
    previous = Map.new(vars, fn {name, _value} -> {name, System.get_env(name)} end)

    Enum.each(vars, fn
      {name, nil} -> System.delete_env(name)
      {name, value} -> System.put_env(name, value)
    end)

    try do
      fun.()
    after
      Enum.each(previous, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end
  end
end
