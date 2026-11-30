defmodule Ztripwire.Tripwire.Client do
  alias Ztripwire.Tripwire.Config

  @timeout 5_000

  def probe(target) do
    case request(:get, target, "/", []) do
      {:ok, body, _cookies} when is_binary(body) ->
        case version(body) do
          nil -> {:error, :not_tripwire}
          version -> {:ok, %{version: version, app_name: app_name(body)}}
        end

      {:ok, _body, _cookies} ->
        {:error, :not_tripwire}

      {:error, reason} ->
        {:error, reason}
    end
  end

  def login(target, username, password) do
    form = %{mode: "login", username: username, password: password, remember: "1"}

    case request(:post, target, "/login.php", form: form, cookies: %{}) do
      {:ok, body, cookies} -> login_result(target, body, cookies)
      {:error, reason} -> {:error, reason}
    end
  end

  def masks(session) do
    case request(:post, session.target, "/masks.php", form: %{}, cookies: session.cookies) do
      {:ok, body, cookies} -> {:ok, body, cookies}
      {:error, reason} -> {:error, reason}
    end
  end

  def refresh(session, params) do
    form = stringify(params)

    request(:post, session.target, "/refresh.php",
      form: form,
      cookies: session.cookies,
      unauthorized: :session_expired
    )
  end

  def occupants(session, system_id) do
    request(:post, session.target, "/occupants.php",
      form: %{systemID: system_id},
      cookies: session.cookies,
      unauthorized: :session_expired
    )
  end

  defp login_result(target, body, cookies) when is_map(body) do
    case body do
      %{"result" => "success", "session" => %{} = session} ->
        {:ok,
         %{
           target: target,
           cookies: cookies,
           character: %{
             id: session["characterID"],
             name: session["characterName"],
             corporation_id: session["corporationID"],
             corporation_name: session["corporationName"],
             admin: truthy(session["admin"]),
             mask: session["mask"]
           },
           mask: session["mask"]
         }}

      %{"error" => message} when is_binary(message) ->
        {:error, {:login_failed, message}}

      _other ->
        {:error, :bad_response}
    end
  end

  defp login_result(_target, _body, _cookies), do: {:error, :bad_response}

  defp request(method, target, path, opts) do
    cookies = Keyword.get(opts, :cookies, %{})
    unauthorized = Keyword.get(opts, :unauthorized, :unauthorized)

    request_opts =
      Config.req_options()
      |> Keyword.merge(
        method: method,
        url: target.base <> path,
        headers: cookie_headers(cookies),
        retry: false,
        receive_timeout: @timeout,
        connect_options: [timeout: @timeout]
      )
      |> put_option(:form, Keyword.get(opts, :form))

    case Req.request(request_opts) do
      {:ok, %Req.Response{} = response} -> handle(response, cookies, unauthorized)
      {:error, reason} -> {:error, transport_error(reason)}
    end
  end

  defp handle(response, cookies, unauthorized) do
    merged = Map.merge(cookies, response_cookies(response))

    case response.status do
      200 -> {:ok, response.body, merged}
      401 -> {:error, unauthorized}
      403 -> {:error, unauthorized}
      404 -> {:error, :not_found}
      429 -> {:error, :rate_limited}
      status when status >= 500 -> {:error, {:http, status}}
      status -> {:error, {:http, status}}
    end
  end

  defp put_option(opts, _key, nil), do: opts
  defp put_option(opts, key, value), do: Keyword.put(opts, key, value)

  defp cookie_headers(cookies) when map_size(cookies) == 0, do: []

  defp cookie_headers(cookies) do
    value =
      cookies
      |> Enum.sort()
      |> Enum.map_join("; ", fn {name, value} -> "#{name}=#{value}" end)

    [{"cookie", value}]
  end

  defp response_cookies(response) do
    response
    |> Req.Response.get_header("set-cookie")
    |> Enum.reduce(%{}, &put_cookie/2)
  end

  defp put_cookie(header, acc) do
    pair =
      header
      |> String.split(";", parts: 2)
      |> List.first()
      |> to_string()
      |> String.trim()

    case String.split(pair, "=", parts: 2) do
      [name, value] when name != "" -> Map.put(acc, name, value)
      _other -> acc
    end
  end

  defp stringify(params) do
    params
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new(fn {key, value} -> {to_string(key), to_string(value)} end)
  end

  defp transport_error(%{reason: :timeout}), do: :timeout
  defp transport_error(%{reason: :connect_timeout}), do: :timeout
  defp transport_error(_reason), do: :unreachable

  defp version(body) do
    case Regex.run(~r/<meta[^>]*name=["']version["'][^>]*content=["']([^"']*)["']/i, body) do
      [_match, version] -> version
      _other -> nil
    end
  end

  defp app_name(body) do
    case Regex.run(~r/<meta[^>]*name=["']app_name["'][^>]*content=["']([^"']*)["']/i, body) do
      [_match, name] -> name
      _other -> nil
    end
  end

  defp truthy(value), do: value in [true, 1, "1", "true"]
end
