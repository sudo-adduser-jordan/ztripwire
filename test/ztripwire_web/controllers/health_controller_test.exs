defmodule ZtripwireWeb.HealthControllerTest do
  use ZtripwireWeb.ConnCase, async: false

  describe "GET /health" do
    test "answers 200 with a no-store JSON body", %{conn: conn} do
      conn = get(conn, "/health")

      assert json_response(conn, 200) == %{"status" => "ok"}
      assert get_resp_header(conn, "cache-control") == ["no-store"]
    end

    test "does not set a session cookie", %{conn: conn} do
      conn = get(conn, "/health")

      assert get_resp_header(conn, "set-cookie") == []
    end
  end
end
