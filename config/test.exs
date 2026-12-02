import Config

partition = System.get_env("MIX_TEST_PARTITION")
partition_suffix = if partition in [nil, ""], do: "", else: "-#{partition}"

repo_options =
  case Ztripwire.Config.Database.backend() do
    :sqlite ->
      [
        database: Path.expand("../priv/db/ztripwire-test#{partition_suffix}.db", __DIR__),
        pool_size: 1,
        journal_mode: :wal,
        busy_timeout: 15_000
      ]

    backend when backend in [:postgres, :mysql] ->
      Ztripwire.Config.Database.connection(:test) ++
        [pool_size: 10, ownership_timeout: 120_000, queue_target: 50, queue_interval: 1000]
  end

config :ztripwire, Ztripwire.Repo, repo_options ++ [pool: Ecto.Adapters.SQL.Sandbox]

config :ztripwire, ZtripwireWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "8nwSJ80OFl6XkdKMV0Q/wsYTQ6W5inMjGlvXAy/T+dISRRj59zttctVr7Vh+gRU8",
  server: false

config :ztripwire, Ztripwire.Vault,
  ciphers: [
    default: {
      Cloak.Ciphers.AES.GCM,
      tag: "AES.GCM.V1", key: Base.decode64!("u2KOwkvRL9KJwyer7hu1+QYL89dFoMWivjrj+UNnd3I=")
    }
  ]

config :ztripwire, Ztripwire.Systems.Catalog, path: nil
config :ztripwire, Ztripwire.Systems.Gates, path: nil
config :ztripwire, Ztripwire.Sde.Store, dir: nil, zip: nil

config :ztripwire, Ztripwire.ESI,
  req_options: [plug: Ztripwire.ESIStub],
  cache: false,
  compatibility_date: "2026-05-18",
  user_agent: "Ztripwire/0.0.1 (test)"

config :ztripwire, Ztripwire.ZKill, enabled: false
config :ztripwire, Ztripwire.EVEScout, enabled: false
config :ztripwire, Ztripwire.SyncServer, prune_on_start: false
config :ztripwire, :topbar_esi, false
config :ztripwire, :pollers_enabled, false
config :ztripwire, :sde_enabled, false
config :ztripwire, :seed_public_mask, false

config :ztripwire, Ztripwire.Log,
  sample_rate: 0.0,
  info_path: "logs/test#{partition_suffix}",
  test_path: "logs/test#{partition_suffix}",
  error_path: "logs/test/errors#{partition_suffix}"

config :logger, level: :warning
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true
