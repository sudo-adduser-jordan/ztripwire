import Config

config :ztripwire, ZtripwireWeb.Endpoint, http: [port: 4000]

if sso_secret = System.get_env("EVESSO_CLIENT_SECRET") || System.get_env("EVESSO_SECRET_KEY") do
  config :ueberauth, Ueberauth.Strategy.EVESSO.OAuth, client_secret: sso_secret
end

if callback_url = System.get_env("EVESSO_CALLBACK_URL") do
  providers =
    :ueberauth
    |> Application.get_env(Ueberauth, [])
    |> Keyword.get(:providers, [])
    |> Keyword.update(:evesso, nil, fn {module, opts} ->
      {module, Keyword.put(opts, :callback_url, callback_url)}
    end)

  if providers do
    config :ueberauth, Ueberauth, providers: providers
  end
end

cloak_key =
  case System.get_env("ZTRIPWIRE_CLOAK_KEY") do
    value when value in [nil, ""] -> nil
    value -> value
  end

if cloak_key do
  config :ztripwire, Ztripwire.Vault,
    ciphers: [
      default: {
        Cloak.Ciphers.AES.GCM,
        tag: "AES.GCM.V1", key: Base.decode64!(cloak_key)
      }
    ]
end

if config_env() == :prod do
  cloak_key = System.get_env("ZTRIPWIRE_CLOAK_KEY")

  if cloak_key in [nil, ""] do
    raise """
    environment variable ZTRIPWIRE_CLOAK_KEY is missing.
    Set it to the base64-encoded 32-byte key used to encrypt ESI refresh tokens.
    For example: openssl rand -base64 32
    """
  end

  secret_key_base = System.get_env("PHX_SECRET_KEY_BASE")

  if secret_key_base in [nil, ""] do
    raise """
    environment variable PHX_SECRET_KEY_BASE is missing.
    Generate one with: mix phx.gen.secret
    """
  end

  config :ztripwire, ZtripwireWeb.Endpoint,
    server: true,
    secret_key_base: secret_key_base,
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}]

  config :ztripwire, Ztripwire.Repo,
    database: Path.expand("priv/db/ztripwire-prod.db"),
    pool_size: 10,
    journal_mode: :wal,
    busy_timeout: 5000
end
