import Config

config :ztripwire, ZtripwireWeb.Endpoint, cache_static_manifest: "priv/static/cache_manifest.json"

config :ztripwire, secure_session: true

config :ztripwire, ZtripwireWeb.Endpoint,
  force_ssl: [
    rewrite_on: [:x_forwarded_proto, :x_forwarded_host, :x_forwarded_port],
    hsts: true,
    host: nil
  ]

config :phoenix, :plug_init_mode, :runtime
config :logger, level: :info
