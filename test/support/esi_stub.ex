defmodule Ztripwire.ESIStub do
  @behaviour Plug

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    path = String.replace_prefix(conn.request_path, "/latest", "")

    case {conn.method, path} do
      {"GET", "/status/"} ->
        Req.Test.json(conn, %{"players" => 1000})

      {"GET", "/universe/system_jumps/"} ->
        Req.Test.json(conn, [])

      {"GET", "/universe/system_kills/"} ->
        Req.Test.json(conn, [])

      {"GET", "/sovereignty/map/"} ->
        Req.Test.json(conn, [])

      {"GET", "/universe/systemjumps/"} ->
        Req.Test.json(conn, [])

      {"GET", "/characters/" <> _} ->
        character_response(conn, path)

      {"GET", "/universe/systems/" <> _} ->
        Req.Test.json(conn, %{
          "name" => "Stub System",
          "security_status" => 0.5,
          "constellation_id" => 20_000_020
        })

      {"GET", "/universe/constellations/" <> _} ->
        Req.Test.json(conn, %{"name" => "Stub Constellation", "region_id" => 10_000_002})

      {"GET", "/universe/regions/" <> _} ->
        Req.Test.json(conn, %{"name" => "Stub Region"})

      {"GET", "/universe/types/" <> _} ->
        Req.Test.json(conn, %{"name" => "Stub Type"})

      {"GET", "/alliances/" <> _} ->
        Req.Test.json(conn, %{"name" => "Stub Alliance"})

      {"GET", "/corporations/" <> _} ->
        Req.Test.json(conn, %{"name" => "Stub Corporation"})

      {"GET", "/route/" <> _} ->
        Req.Test.json(conn, [30_000_142, 30_000_143])

      {"POST", "/universe/ids/"} ->
        Req.Test.json(conn, %{"systems" => []})

      _ ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(404, ~s({"error":"not found"}))
    end
  end

  defp character_response(conn, path) do
    cond do
      String.ends_with?(path, "/location/") ->
        Req.Test.json(conn, %{"solar_system_id" => 30_000_142})

      String.ends_with?(path, "/ship/") ->
        Req.Test.json(conn, %{"ship_name" => "Stub Ship", "ship_type_id" => 670})

      String.ends_with?(path, "/online/") ->
        Req.Test.json(conn, %{"online" => true})

      String.ends_with?(path, "/roles/") ->
        Req.Test.json(conn, %{"roles" => []})

      String.ends_with?(path, "/titles/") ->
        Req.Test.json(conn, [])

      true ->
        Req.Test.json(conn, %{"name" => "Stub Character", "corporation_id" => 1})
    end
  end
end
