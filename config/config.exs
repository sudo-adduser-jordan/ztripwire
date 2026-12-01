import Config

config :ueberauth, Ueberauth,
  providers: [
    evesso:
      {Ueberauth.Strategy.EVESSO,
       [
         uid_field: :character_id,
         default_scope:
           ~w(esi-location.read_location.v1 esi-location.read_ship_type.v1 esi-characters.read_corporation_roles.v1 esi-location.read_online.v1 esi-characters.read_titles.v1 esi-ui.write_waypoint.v1 esi-ui.open_window.v1)
           |> Enum.join(" ")
       ]}
  ]

config :ueberauth, Ueberauth.Strategy.EVESSO.OAuth,
  client_id: {:system, "EVESSO_CLIENT_ID"},
  client_secret: {:system, "EVESSO_CLIENT_SECRET"}

config :ztripwire, Ztripwire.ESI,
  base_url: "https://esi.evetech.net/latest",
  user_agent: "Ztripwire/0.0.1 (+https://github.com/sudo-adduser-jordan/ztripwire)",
  compatibility_date: "2026-05-18",
  cache: true,
  interactive_quota: 120,
  poller_quota: 600,
  background_quota: 60,
  poller_reserve: 0.1,
  background_reserve: 0.5

config :ztripwire,
  ecto_repos: [Ztripwire.Repo],
  generators: [timestamp_type: :utc_datetime]

config :ztripwire, ZtripwireWeb.Endpoint,
  url: [host: "localhost"],
  check_origin: :conn,
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: ZtripwireWeb.ErrorHTML, json: ZtripwireWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Ztripwire.PubSub,
  live_view: [signing_salt: "2qoLjCJq"]

config :esbuild,
  version: "0.25.4",
  ztripwire: [
    args: ~w(
      app=./js/app.js
      dashboard=./js/dashboard
      --bundle
      --target=es2022
      --outdir=../priv/static/assets/js
      --external:/fonts/*
      --external:/images/*
      --alias:@=.
      ),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

config :tailwind,
  version: "4.1.12",
  ztripwire: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

config :ztripwire, Ztripwire.Systems.Catalog,
  path: Path.expand("../priv/sde/eve-online-static-data-latest-jsonl.zip", __DIR__)

config :ztripwire, Ztripwire.Systems.Gates,
  path: Path.expand("../priv/sde/eve-online-static-data-latest-jsonl.zip", __DIR__)

config :ztripwire, :environment, config_env()

config :ztripwire, Ztripwire.Log,
  service: "ztripwire",
  sample_rate: 1.0,
  retention_days: 14,
  info_path: "logs/test",
  test_path: "logs/test",
  error_path: "logs/errors",
  commit_hash: System.get_env("COMMIT_HASH") || System.get_env("GITHUB_SHA") || "unknown"

config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
