import Config

config :ztripwire, Ztripwire.Repo,
  database: Path.expand("../priv/db/ztripwire-dev.db", __DIR__),
  pool_size: 5,
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  journal_mode: :wal,
  busy_timeout: 5000

config :ztripwire, Ztripwire.Vault,
  ciphers: [
    default: {
      Cloak.Ciphers.AES.GCM,
      tag: "AES.GCM.V1", key: Base.decode64!("u2KOwkvRL9KJwyer7hu1+QYL89dFoMWivjrj+UNnd3I=")
    }
  ]

config :ztripwire, ZtripwireWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}],
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "d6Em9Z/PYa9kQOeMPRR/ChECGgNrfYgyGu61Rji27OuX/XAsGgxPDe0tIYyx8djf",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:ztripwire, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:ztripwire, ~w(--watch)]}
  ]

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
