defmodule ZtripwireWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :ztripwire

  @session_options [
    store: :cookie,
    key: "_ztripwire_key",
    signing_salt: "QM3KL2rn",
    encryption_salt: "ztripwire-session",
    same_site: "Lax",
    secure: Application.compile_env(:ztripwire, :secure_session, false),
    max_age: 14 * 24 * 60 * 60
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug Plug.Static,
    at: "/",
    from: :ztripwire,
    gzip: not code_reloading?,
    only: ZtripwireWeb.static_paths(),
    raise_on_missing_only: code_reloading?

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :ztripwire
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId
  plug ZtripwireWeb.Plugs.ClientIp
  plug ZtripwireWeb.Plugs.WideEvent
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    length: 1_000_000,
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options
  plug ZtripwireWeb.Router
end
