defmodule ZtripwireWeb.ApiController do
  use ZtripwireWeb, :controller

  alias Ztripwire.Mapping
  alias Ztripwire.Masks
  alias ZtripwireWeb.Plugs.WideEvent

  plug :require_api_token

  def signatures(conn, params) do
    respond(conn, params["mask_id"], fn mask ->
      systems = Mapping.list_systems(mask.id)

      data =
        Enum.flat_map(systems, fn s ->
          Enum.map(Mapping.list_signatures(s.id), &sig_json(&1, s))
        end)

      %{signatures: data}
    end)
  end

  def wormholes(conn, params) do
    respond(conn, params["mask_id"], fn mask ->
      data =
        Enum.map(Mapping.list_connections_with_endpoints(mask.id), fn {c, from, to} ->
          wormhole_json(c, from, to)
        end)

      %{wormholes: data}
    end)
  end

  def comments(conn, params) do
    respond(conn, params["mask_id"], fn mask ->
      systems = Mapping.list_systems(mask.id)

      data =
        Enum.flat_map(systems, fn s ->
          Enum.map(Mapping.list_comments(s.id), &comment_json(&1, s))
        end)

      %{comments: data}
    end)
  end

  def statistics(conn, params) do
    respond(conn, params["mask_id"], fn mask -> Mapping.map_statistics(mask.id) end)
  end

  defp respond(conn, mask_id, build) do
    case fetch_mask(mask_id) do
      {:ok, mask} ->
        conn
        |> api_outcome("ok", mask.id)
        |> json(build.(mask))

      {:error, :invalid} ->
        conn
        |> api_outcome("invalid_mask_id", nil)
        |> put_status(:bad_request)
        |> json(%{error: "mask_id required"})

      {:error, :unknown} ->
        conn
        |> api_outcome("unknown_mask", integer(mask_id))
        |> put_status(:not_found)
        |> json(%{error: "unknown mask"})
    end
  end

  defp api_outcome(conn, outcome, mask_id) do
    WideEvent.put(conn, api: %{outcome: outcome, mask_id: mask_id})
  end

  defp fetch_mask(mask_id) do
    case integer(mask_id) do
      nil ->
        {:error, :invalid}

      id ->
        case Masks.get_mask(id) do
          %{} = mask -> if allowed_mask?(mask), do: {:ok, mask}, else: {:error, :unknown}
          nil -> {:error, :unknown}
        end
    end
  end

  defp integer(mask_id) do
    case Integer.parse(to_string(mask_id)) do
      {id, ""} -> id
      _ -> nil
    end
  end

  defp allowed_mask?(mask) do
    case allowed_mask_ids() do
      [] -> true
      ids -> mask.id in ids
    end
  end

  defp allowed_mask_ids do
    "ZTRIPWIRE_API_MASKS"
    |> System.get_env()
    |> to_string()
    |> String.split(",", trim: true)
    |> Enum.flat_map(fn value ->
      case Integer.parse(String.trim(value)) do
        {id, ""} -> [id]
        _ -> []
      end
    end)
  end

  defp require_api_token(conn, _opts) do
    expected = System.get_env("TRIPWIRE_API", Application.get_env(:ztripwire, :api_token, ""))

    token =
      conn
      |> get_req_header("x-api-token")
      |> List.first() || ""

    cond do
      expected in [nil, ""] ->
        conn
        |> WideEvent.put(api: %{outcome: "disabled", token_present: token != ""})
        |> put_status(:forbidden)
        |> json(%{error: "API disabled"})
        |> halt()

      Plug.Crypto.secure_compare(token, expected) ->
        conn

      true ->
        conn
        |> WideEvent.put(api: %{outcome: "unauthorized", token_present: token != ""})
        |> put_status(:unauthorized)
        |> json(%{error: "invalid token"})
        |> halt()
    end
  end

  defp sig_json(sig, system) do
    %{
      id: sig.sig_id,
      system: system.name,
      type: sig.site_type,
      name: sig.type_name,
      life_length: sig.life_length,
      updated_at: sig.updated_at
    }
  end

  defp wormhole_json(conn, from, to) do
    %{
      id: conn.id,
      from: from.name,
      to: to.name,
      type: conn.hole_type,
      mass: conn.mass_status,
      time: conn.time_status,
      ship_size: conn.ship_size
    }
  end

  defp comment_json(comment, system) do
    %{
      id: comment.id,
      system: system.name,
      body: comment.body,
      by: comment.character && comment.character.name
    }
  end
end
