defmodule ZtripwireWeb.Router do
  use ZtripwireWeb, :router

  defp load_current_user(conn, _opts) do
    case ZtripwireWeb.SessionUser.get(get_session(conn)) do
      %{id: eve_id} ->
        case Ztripwire.Accounts.get_character_by_eve_id(eve_id) do
          nil -> assign(conn, :current_user, nil)
          character -> assign(conn, :current_user, %{id: character.eve_id, name: character.name})
        end

      _ ->
        assign(conn, :current_user, nil)
    end
  end

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {ZtripwireWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_security_headers
    plug :load_current_user
  end

  defp put_security_headers(conn, _opts) do
    nonce = Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)

    csp =
      [
        "default-src 'self'",
        "base-uri 'self'",
        "object-src 'none'",
        "frame-ancestors 'none'",
        "form-action 'self'",
        "script-src 'self' 'nonce-#{nonce}'",
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data: https://images.evetech.net",
        "font-src 'self'",
        "media-src 'self'",
        "connect-src #{connect_src(conn)}"
      ]
      |> Enum.join("; ")

    conn
    |> assign(:csp_nonce, nonce)
    |> put_secure_browser_headers(%{
      "content-security-policy" => csp,
      "cross-origin-opener-policy" => "same-origin",
      "permissions-policy" => "camera=(), microphone=(), geolocation=()",
      "x-frame-options" => "DENY"
    })
  end

  defp connect_src(conn) do
    [socket_origin(conn), "'self'" | configured_connect_srcs()]
    |> Enum.uniq()
    |> Enum.join(" ")
  end

  defp socket_origin(conn) do
    scheme = if conn.scheme == :https, do: "wss", else: "ws"
    host = if String.contains?(conn.host, ":"), do: "[#{conn.host}]", else: conn.host
    "#{scheme}://#{host}:#{conn.port}"
  end

  defp configured_connect_srcs do
    :ztripwire
    |> Application.get_env(:csp_connect_src, [])
    |> List.wrap()
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug ZtripwireWeb.Plugs.RateLimit, bucket: :api, limit: 60, mode: :api
  end

  pipeline :auth_limit do
    plug ZtripwireWeb.Plugs.RateLimit, bucket: :auth, limit: 30, mode: :browser
  end

  pipeline :client do
    plug ZtripwireWeb.Plugs.RemoteClientGate
  end

  scope "/", ZtripwireWeb do
    pipe_through []

    get "/health", HealthController, :index
  end

  scope "/api", ZtripwireWeb do
    pipe_through :api
    get "/signatures", ApiController, :signatures
    get "/wormholes", ApiController, :wormholes
    get "/comments", ApiController, :comments
    get "/statistics", ApiController, :statistics
  end

  scope "/", ZtripwireWeb do
    pipe_through [:browser, :client]

    live_session :client, on_mount: [{ZtripwireWeb.Live.RemoteGate, :default}] do
      live "/connect", ConnectLive
    end
  end

  scope "/", ZtripwireWeb do
    pipe_through :browser
    get "/", HomeController, :home

    live_session :dashboard, on_mount: [{ZtripwireWeb.Live.Log, :default}] do
      live "/dashboard", DashboardLive
      live "/:system_name", DashboardLive
    end
  end

  scope "/auth", ZtripwireWeb do
    pipe_through [:browser, :auth_limit]
    post "/session/mask/:id", AuthController, :mask_session
    post "/session/:eve_id", AuthController, :switch_session
    get "/:provider", AuthController, :request
    get "/:provider/callback", AuthController, :callback
    delete "/logout", AuthController, :delete
  end

  if Application.compile_env(:ztripwire, :dev_routes) do
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard",
        metrics: ZtripwireWeb.Telemetry,
        ecto_repos: [Ztripwire.Repo]
    end
  end
end
