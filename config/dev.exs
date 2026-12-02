import Config

repo_options =
  case Ztripwire.Config.Database.backend() do
    :sqlite ->
      [
        database: Path.expand("../priv/db/ztripwire-dev.db", __DIR__),
        pool_size: 5,
        journal_mode: :wal,
        busy_timeout: 5000
      ]

    backend when backend in [:postgres, :mysql] ->
      Ztripwire.Config.Database.connection(:dev) ++
        [pool_size: 10, queue_target: 50, queue_interval: 1000]
  end

config :ztripwire,
       Ztripwire.Repo,
       repo_options ++ [stacktrace: true, show_sensitive_data_on_connection_error: true]

watchers =
  if System.get_env("ZTRIPWIRE_NO_WATCHERS") == "1" do
    []
  else
    [
      esbuild: {Esbuild, :install_and_run, [:ztripwire, ~w(--sourcemap=inline --watch)]},
      tailwind: {Tailwind, :install_and_run, [:ztripwire, ~w(--watch)]}
    ]
  end

config :ztripwire, ZtripwireWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}],
  code_reloader: true,
  debug_errors: true,
  watchers: watchers

config :ztripwire, ZtripwireWeb.Endpoint,
  live_reload: [
    web_console_logger: true,
    patterns: [
      ~r"priv/gettext/.*\.po$",
      ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$",
      ~r"lib/ztripwire_web/(controllers|live|components|router)/.*\.(ex|heex)$"
    ]
  ]

config :ztripwire, dev_routes: true

config :logger, :default_formatter, format: "[$level] $message\n"

config :phoenix, :stacktrace_depth, 20

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  debug_heex_annotations: true,
  debug_attributes: true,
  enable_expensive_runtime_checks: true
