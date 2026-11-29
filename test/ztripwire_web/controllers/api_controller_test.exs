defmodule ZtripwireWeb.ApiControllerTest do
  use ZtripwireWeb.ConnCase, async: false

  alias Ztripwire.TestFixtures

  setup do
    previous = System.get_env("TRIPWIRE_API")
    System.put_env("TRIPWIRE_API", "secret-token")

    on_exit(fn ->
      if previous do
        System.put_env("TRIPWIRE_API", previous)
      else
        System.delete_env("TRIPWIRE_API")
      end
    end)

    {:ok, mask: TestFixtures.demo_mask()}
  end

  test "rejects every request when no token is configured", %{conn: conn, mask: mask} do
    System.delete_env("TRIPWIRE_API")

    conn =
      conn
      |> put_req_header("x-api-token", "secret-token")
      |> get("/api/signatures?mask_id=#{mask.id}")

    assert json_response(conn, 403) == %{"error" => "API disabled"}
  end

  test "accepts the token from the header", %{conn: conn, mask: mask} do
    conn =
      conn
      |> put_req_header("x-api-token", "secret-token")
      |> get("/api/signatures?mask_id=#{mask.id}")

    assert %{"signatures" => _} = json_response(conn, 200)
  end

  test "rejects the token in the query string", %{conn: conn, mask: mask} do
    conn = get(conn, "/api/signatures?mask_id=#{mask.id}&token=secret-token")

    assert json_response(conn, 401) == %{"error" => "invalid token"}
  end

  test "rejects a wrong token", %{conn: conn, mask: mask} do
    conn =
      conn
      |> put_req_header("x-api-token", "wrong")
      |> get("/api/signatures?mask_id=#{mask.id}")

    assert json_response(conn, 401) == %{"error" => "invalid token"}
  end

  test "rejects an unknown mask", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-api-token", "secret-token")
      |> get("/api/signatures?mask_id=999999")

    assert json_response(conn, 404) == %{"error" => "unknown mask"}
  end

  test "rejects a missing or non numeric mask id", %{conn: conn} do
    conn = put_req_header(conn, "x-api-token", "secret-token")

    assert json_response(get(conn, "/api/signatures"), 400) == %{"error" => "mask_id required"}

    assert json_response(get(conn, "/api/signatures?mask_id=abc"), 400) == %{
             "error" => "mask_id required"
           }
  end

  test "honours the configured mask allowlist", %{conn: conn, mask: mask} do
    previous = System.get_env("ZTRIPWIRE_API_MASKS")
    System.put_env("ZTRIPWIRE_API_MASKS", Integer.to_string(mask.id))

    on_exit(fn ->
      if previous do
        System.put_env("ZTRIPWIRE_API_MASKS", previous)
      else
        System.delete_env("ZTRIPWIRE_API_MASKS")
      end
    end)

    conn = put_req_header(conn, "x-api-token", "secret-token")

    assert %{"signatures" => _} =
             conn |> get("/api/signatures?mask_id=#{mask.id}") |> json_response(200)

    System.put_env("ZTRIPWIRE_API_MASKS", Integer.to_string(mask.id + 1000))

    assert conn |> get("/api/signatures?mask_id=#{mask.id}") |> json_response(404) == %{
             "error" => "unknown mask"
           }
  end

  test "rate limits repeated requests per client", %{conn: conn, mask: mask} do
    conn = put_req_header(conn, "x-api-token", "secret-token")
    responses = Enum.map(1..62, fn _ -> get(conn, "/api/signatures?mask_id=#{mask.id}") end)

    assert Enum.all?(Enum.take(responses, 60), &(&1.status == 200))
    assert List.last(responses).status == 429
    assert get_resp_header(List.last(responses), "retry-after") != []
  end

  test "records the mask id on the request wide event", %{conn: conn, mask: mask} do
    conn =
      conn
      |> put_req_header("x-api-token", "secret-token")
      |> get("/api/signatures?mask_id=#{mask.id}")

    assert json_response(conn, 200)
    assert %{api: %{outcome: "ok", mask_id: mask_id}} = conn.private[:wide_event]
    assert mask_id == mask.id
  end

  test "records the rejection on the request wide event", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-api-token", "secret-token")
      |> get("/api/signatures?mask_id=999999")

    assert json_response(conn, 404)
    assert %{api: %{outcome: "unknown_mask", mask_id: 999_999}} = conn.private[:wide_event]

    conn =
      build_conn()
      |> put_req_header("x-api-token", "wrong")
      |> get("/api/signatures?mask_id=999999")

    assert json_response(conn, 401)
    assert %{api: %{outcome: "unauthorized", token_present: true}} = conn.private[:wide_event]
  end

  test "records the rate limit that rejected a request", %{conn: conn, mask: mask} do
    conn = put_req_header(conn, "x-api-token", "secret-token")

    rejected =
      1..61
      |> Enum.map(fn _ -> get(conn, "/api/signatures?mask_id=#{mask.id}") end)
      |> List.last()

    assert rejected.status == 429

    assert %{rate_limit: %{rejected: true, bucket: :api, limit: 60}} =
             rejected.private[:wide_event]
  end
end
