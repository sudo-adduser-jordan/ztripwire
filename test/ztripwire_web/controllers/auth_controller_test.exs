defmodule ZtripwireWeb.AuthControllerTest do
  use ZtripwireWeb.ConnCase, async: false

  test "failed SSO callback flashes the failure reason", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      conn = get(conn, "/auth/evesso/callback?code=code&state=wrong")

      assert redirected_to(conn) == "/"
      assert get_session(conn, "phoenix_flash")["error"] =~ "EVE SSO login failed"
      assert get_session(conn, "phoenix_flash")["error"] =~ "login session expired"
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "SSO callback without a state parameter is rejected", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    count = length(Ztripwire.Accounts.list_characters())

    try do
      conn = get(conn, "/auth/evesso/callback?code=code")

      assert redirected_to(conn) == "/"
      assert get_session(conn, "phoenix_flash")["error"] =~ "login session expired"
      assert length(Ztripwire.Accounts.list_characters()) == count
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "SSO request redirects to EVE with a state parameter and state cookie", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    try do
      conn = get(conn, "/auth/evesso")

      assert redirected_to(conn, 302) =~ "login.eveonline.com/v2/oauth/authorize"

      assert %{"state" => state} =
               conn
               |> redirected_to(302)
               |> URI.parse()
               |> Map.fetch!(:query)
               |> URI.decode_query()

      assert is_binary(state) and state != ""
      assert %{value: signed} = conn.resp_cookies["ueberauth.state_param"]
      assert is_binary(signed) and signed != state
    after
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "SSO callback with a matching state cookie passes the CSRF checks", %{conn: conn} do
    System.put_env("EVESSO_CLIENT_ID", "test-id")
    System.put_env("EVESSO_CLIENT_SECRET", "test-secret")

    config = Application.get_env(:ueberauth, Ueberauth.Strategy.EVESSO.OAuth)

    Application.put_env(
      :ueberauth,
      Ueberauth.Strategy.EVESSO.OAuth,
      Keyword.put(config, :token_url, "http://127.0.0.1:1/token")
    )

    try do
      request_conn = get(conn, "/auth/evesso")

      state =
        request_conn
        |> redirected_to(302)
        |> URI.parse()
        |> Map.fetch!(:query)
        |> URI.decode_query()
        |> Map.fetch!("state")

      signed = request_conn.resp_cookies["ueberauth.state_param"].value

      conn =
        build_conn()
        |> put_req_header("cookie", "ueberauth.state_param=#{signed}")
        |> get("/auth/evesso/callback?code=code&state=#{state}")

      flash = get_session(conn, "phoenix_flash")["error"]

      assert redirected_to(conn) == "/"
      assert flash =~ "EVE SSO login failed"
      assert byte_size(flash) < 200
      refute flash =~ "login session expired"
      refute flash =~ "Cross-Site Request Forgery"
    after
      Application.put_env(:ueberauth, Ueberauth.Strategy.EVESSO.OAuth, config)
      System.delete_env("EVESSO_CLIENT_ID")
      System.delete_env("EVESSO_CLIENT_SECRET")
    end
  end

  test "SSO callback without configured credentials stays in demo mode", %{conn: conn} do
    System.delete_env("EVESSO_CLIENT_ID")
    System.delete_env("EVESSO_CLIENT_SECRET")
    System.delete_env("EVESSO_SECRET_KEY")

    conn = get(conn, "/auth/evesso")

    assert redirected_to(conn) == "/"
    assert get_session(conn, "phoenix_flash")["info"] =~ "demo mode"
  end

  defp post_session(conn, path) do
    conn =
      conn
      |> put_private(:plug_skip_csrf_protection, false)
      |> get("/")

    Plug.CSRFProtection.load_state(conn.secret_key_base, get_session(conn, "_csrf_token"))
    token = Plug.CSRFProtection.get_csrf_token()

    post(conn, path, %{"_csrf_token" => token})
  end

  test "session switch endpoint rejects anonymous switches", %{conn: conn} do
    {:ok, _character} =
      Ztripwire.Accounts.upsert_character(%{eve_id: 77_001, name: "Session Char"})

    conn = post_session(conn, "/auth/session/77001")

    assert conn.status == 404
    assert get_session(conn, "current_user") == nil
  end

  test "session switch endpoint accepts a character already in the session", %{conn: conn} do
    {:ok, main} =
      Ztripwire.Accounts.upsert_character(%{
        eve_id: 78_500,
        name: "Switch Main",
        owner_hash: "switch-account"
      })

    {:ok, alt} =
      Ztripwire.Accounts.upsert_character(%{
        eve_id: 78_501,
        name: "Switch Alt",
        owner_hash: "switch-account"
      })

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => main.eve_id, "name" => main.name},
        "character_ids" => [main.eve_id, alt.eve_id]
      })
      |> post_session("/auth/session/#{alt.eve_id}")

    assert conn.status == 204
    assert get_session(conn, "current_user")["id"] == alt.eve_id
    assert alt.eve_id in get_session(conn, "character_ids")
  end

  test "session switch endpoint rejects a character outside the session account", %{
    conn: conn
  } do
    {:ok, main} = Ztripwire.Accounts.upsert_character(%{eve_id: 78_510, name: "Main"})
    {:ok, _other} = Ztripwire.Accounts.upsert_character(%{eve_id: 78_511, name: "Other"})

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => main.eve_id, "name" => main.name},
        "character_ids" => [main.eve_id]
      })
      |> post_session("/auth/session/78511")

    assert conn.status == 404
    assert get_session(conn, "current_user")["id"] == main.eve_id
  end

  test "session switch endpoint rejects GET", %{conn: conn} do
    assert get(conn, "/auth/session/123").status == 404
  end

  test "session switch endpoint rejects unknown characters", %{conn: conn} do
    conn = post_session(conn, "/auth/session/999999")

    assert conn.status == 404
    assert get_session(conn, "current_user") == nil
  end

  test "mask session endpoint stores a visible mask without redirecting", %{conn: conn} do
    {:ok, character} =
      Ztripwire.Accounts.upsert_character(%{
        eve_id: 77_100,
        name: "Mask Char",
        corporation_id: 98_700_001,
        corporation_name: "Mask Corp"
      })

    {:ok, mask} = Ztripwire.Masks.ensure_corporation_mask(character)

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => character.eve_id, "name" => character.name}
      })
      |> post_session("/auth/session/mask/#{mask.id}")

    assert conn.status == 204
    assert get_session(conn, "mask_id") == mask.id
  end

  test "mask session endpoint rejects a mask the session cannot see", %{conn: conn} do
    {:ok, character} =
      Ztripwire.Accounts.upsert_character(%{eve_id: 77_200, name: "Outsider Char"})

    {:ok, foreign} = Ztripwire.Masks.create_mask(%{name: "Foreign Corp", kind: "corporation"})

    conn =
      conn
      |> Plug.Test.init_test_session(%{
        "current_user" => %{"id" => character.eve_id, "name" => character.name}
      })
      |> post_session("/auth/session/mask/#{foreign.id}")

    assert conn.status == 404
    assert get_session(conn, "mask_id") == nil
  end

  test "mask session endpoint rejects the demo mask and unknown ids", %{conn: conn} do
    demo = Ztripwire.TestFixtures.demo_mask()

    conn = post_session(conn, "/auth/session/mask/#{demo.id}")

    assert conn.status == 404
    assert get_session(conn, "mask_id") == nil

    conn = post_session(conn, "/auth/session/mask/999999")

    assert conn.status == 404
    assert get_session(conn, "mask_id") == nil
  end

  test "session endpoints reject a missing CSRF token", %{conn: conn} do
    conn = put_private(conn, :plug_skip_csrf_protection, false)

    assert_raise Plug.CSRFProtection.InvalidCSRFTokenError, fn ->
      post(conn, "/auth/session/123")
    end
  end
end
