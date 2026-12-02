import Config

config :ztripwire, ZtripwireWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT") || "4000")]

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

if config_env() in [:dev, :prod] do
  secrets_dir = Path.expand("../priv/secrets/#{config_env()}", __DIR__)

  present = fn
    value when value in [nil, ""] ->
      nil

    value ->
      case String.trim(value) do
        "" -> nil
        trimmed -> trimmed
      end
  end

  read_secret = fn name ->
    path = Path.join(secrets_dir, name)

    case File.read(path) do
      {:ok, value} ->
        value |> String.trim() |> present.()

      {:error, :enoent} ->
        nil

      {:error, reason} ->
        raise """
        could not read #{path}: #{:file.format_error(reason)}.
        Check the permissions on priv/secrets/#{config_env()} or run: task secrets
        """
    end
  end

  fetch_secret = fn env_var, file, fallback ->
    cond do
      value = present.(System.get_env(env_var)) -> value
      value = read_secret.(file) -> value
      true -> fallback.()
    end
  end

  cloak_key =
    fetch_secret.("ZTRIPWIRE_CLOAK_KEY", "cloak_key", fn ->
      if config_env() == :dev do
        # The development key that shipped before secrets were generated. Keep it as a
        # fallback so an existing priv/db/ztripwire-dev.db stays readable.
        "u2KOwkvRL9KJwyer7hu1+QYL89dFoMWivjrj+UNnd3I="
      else
        raise """
        ZTRIPWIRE_CLOAK_KEY is missing.

        Set it to the base64-encoded 32-byte key that encrypts ESI refresh tokens, or
        restore priv/secrets/prod/cloak_key. Run `task secrets` to create the file for a
        new database. A new key must never be generated for an existing
        priv/db/ztripwire-prod.db, because stored refresh tokens would become unreadable.
        """
      end
    end)

  cloak_key_bytes =
    case Base.decode64(cloak_key) do
      {:ok, key} when byte_size(key) == 32 ->
        key

      _ ->
        raise """
        ZTRIPWIRE_CLOAK_KEY (or priv/secrets/#{config_env()}/cloak_key) must be the
        base64 encoding of exactly 32 bytes. Generate one with:
        head -c 32 /dev/urandom | base64 | tr -d '\\n'
        """
    end

  secret_key_base =
    fetch_secret.("PHX_SECRET_KEY_BASE", "phx_secret_key_base", fn ->
      cond do
        value = present.(System.get_env("SECRET_KEY_BASE")) ->
          value

        config_env() == :dev ->
          # The development key that shipped before secrets were generated. Sessions are
          # disposable, but keeping it makes a direct `mix phx.server` work without `task`.
          "d6Em9Z/PYa9kQOeMPRR/ChECGgNrfYgyGu61Rji27OuX/XAsGgxPDe0tIYyx8djf"

        true ->
          raise """
          PHX_SECRET_KEY_BASE is missing.

          Set it to a secret of at least 64 bytes (Gigalixir provides SECRET_KEY_BASE,
          which is used instead), or restore priv/secrets/prod/phx_secret_key_base.
          Run `task secrets` to create the file. Generate one with: mix phx.gen.secret
          """
      end
    end)

  if byte_size(secret_key_base) < 64 do
    raise """
    PHX_SECRET_KEY_BASE (or priv/secrets/#{config_env()}/phx_secret_key_base) must be at
    least 64 bytes. Generate one with: mix phx.gen.secret
    """
  end

  config :ztripwire, Ztripwire.Vault,
    ciphers: [
      default: {
        Cloak.Ciphers.AES.GCM,
        tag: "AES.GCM.V1", key: cloak_key_bytes
      }
    ]

  config :ztripwire, ZtripwireWeb.Endpoint, secret_key_base: secret_key_base

  sde_archive = "eve-online-static-data-latest-jsonl.zip"

  sde_path =
    cond do
      path = System.get_env("ZTRIPWIRE_SDE_PATH") ->
        path

      root = System.get_env("RELEASE_ROOT") ->
        root
        |> Path.join("lib/ztripwire-*/priv/sde/#{sde_archive}")
        |> Path.wildcard()
        |> case do
          [path | _] -> path
          [] -> Path.join(root, "priv/sde/#{sde_archive}")
        end

      true ->
        Path.expand("../priv/sde/#{sde_archive}", __DIR__)
    end

  config :ztripwire, :sde_path, sde_path
  config :ztripwire, Ztripwire.Systems.Catalog, path: sde_path
  config :ztripwire, Ztripwire.Systems.Gates, path: sde_path

  sde_dir =
    cond do
      path = System.get_env("ZTRIPWIRE_SDE_DIR") ->
        path

      root = System.get_env("RELEASE_ROOT") ->
        root
        |> Path.join("lib/ztripwire-*/priv/sde/extracted")
        |> Path.wildcard()
        |> case do
          [path | _] -> path
          [] -> Path.join(root, "priv/sde/extracted")
        end

      true ->
        Path.expand("../priv/sde/extracted", __DIR__)
    end

  config :ztripwire, Ztripwire.Sde.Store, dir: sde_dir, zip: sde_path
end

if config_env() == :prod do
  config :ztripwire, ZtripwireWeb.Endpoint,
    server: true,
    http: [
      ip: {0, 0, 0, 0, 0, 0, 0, 0},
      port: String.to_integer(System.get_env("PORT") || "4000")
    ]

  configured_origins =
    System.get_env("ZTRIPWIRE_ALLOWED_ORIGINS", "https://ztripwire.gigalixirapp.com")

  allowed_origins =
    configured_origins
    |> String.split(",", trim: true)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))

  allowed_origins =
    if allowed_origins == [], do: ["https://ztripwire.gigalixirapp.com"], else: allowed_origins

  config :ztripwire, ZtripwireWeb.Endpoint, check_origin: allowed_origins

  database_url =
    case System.get_env("DATABASE_URL") do
      nil -> nil
      value -> if String.trim(value) == "", do: nil, else: String.trim(value)
    end

  database_scheme =
    case database_url do
      nil -> nil
      url -> URI.parse(url).scheme |> to_string() |> String.downcase()
    end

  explicit_backend =
    case System.get_env("ZTRIPWIRE_DB_BACKEND") do
      nil ->
        nil

      value ->
        if String.trim(value) == "", do: nil, else: value |> String.trim() |> String.downcase()
    end

  backend =
    case explicit_backend do
      "sqlite" ->
        :sqlite

      "postgres" ->
        :postgres

      "postgresql" ->
        :postgres

      "mysql" ->
        :mysql

      "mysql2" ->
        :mysql

      nil ->
        case database_scheme do
          "postgres" -> :postgres
          "postgresql" -> :postgres
          "mysql" -> :mysql
          "mysql2" -> :mysql
          _ -> :sqlite
        end

      _ ->
        :sqlite
    end

  ssl? =
    System.get_env("ZTRIPWIRE_DB_SSL") in ["1", "true", "TRUE", "yes"] or
      String.contains?(database_url || "", "ssl=true") or
      String.contains?(database_url || "", "sslmode=")

  repo_options =
    case backend do
      :sqlite ->
        [
          database: Path.expand("priv/db/ztripwire-prod.db"),
          pool_size: 10,
          journal_mode: :wal,
          busy_timeout: 5000
        ]

      backend when backend in [:postgres, :mysql] ->
        base = [
          url: database_url,
          pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
          queue_target: 50,
          queue_interval: 1000
        ]

        case backend do
          :postgres ->
            postgres_ssl =
              if ssl? do
                [ssl: [verify: :verify_none]]
              else
                []
              end

            base ++ postgres_ssl ++ [parameters: [application_name: "ztripwire"]]

          :mysql ->
            mysql_ssl = if ssl?, do: [ssl: true], else: []
            base ++ mysql_ssl ++ [charset: "utf8mb4"]
        end
    end

  config :ztripwire, Ztripwire.Repo, repo_options
end
