import Config

defmodule Ztripwire.Config.Database do
  @moduledoc false

  @schemes %{
    "postgres" => :postgres,
    "postgresql" => :postgres,
    "mysql" => :mysql,
    "mysql2" => :mysql,
    "sqlserver" => :sqlserver,
    "mssql" => :sqlserver,
    "tds" => :sqlserver
  }

  def backend do
    case System.get_env("ZTRIPWIRE_DB_BACKEND") do
      value when value in [nil, ""] -> backend_from_url()
      value -> backend_from_name!(value |> String.trim() |> String.downcase())
    end
  end

  def adapter do
    case backend() do
      :sqlite -> Ecto.Adapters.SQLite3
      :postgres -> Ecto.Adapters.Postgres
      :mysql -> Ecto.Adapters.MyXQL
      :sqlserver -> unsupported!()
    end
  end

  def connection(config_env) do
    case backend() do
      :sqlite ->
        []

      :postgres ->
        [url: url_for(config_env)]
        |> Keyword.merge(ssl_options())
        |> Keyword.put(:parameters, application_name: "ztripwire")

      :mysql ->
        [url: url_for(config_env)]
        |> Keyword.merge(ssl_options())
        |> Keyword.put(:charset, "utf8mb4")

      :sqlserver ->
        unsupported!()
    end
  end

  def url do
    case System.get_env("DATABASE_URL") do
      nil -> nil
      value -> if String.trim(value) == "", do: nil, else: String.trim(value)
    end
  end

  defp backend_from_url do
    case url() do
      nil -> :sqlite
      url -> backend_from_scheme!(URI.parse(url).scheme || "")
    end
  end

  defp backend_from_scheme!(scheme) do
    case Map.fetch(@schemes, scheme) do
      {:ok, backend} ->
        backend

      :error ->
        raise """
        DATABASE_URL uses an unsupported scheme.

        Use one of postgres://, postgresql://, mysql://, mysql2:// or
        sqlserver:// (or leave DATABASE_URL unset to use SQLite).
        """
    end
  end

  defp backend_from_name!(name) do
    case name do
      "sqlite" ->
        :sqlite

      "postgres" ->
        :postgres

      "postgresql" ->
        :postgres

      "mysql" ->
        :mysql

      "sqlserver" ->
        :sqlserver

      other ->
        raise "ZTRIPWIRE_DB_BACKEND=#{other} is not one of sqlite, postgres, mysql, sqlserver"
    end
  end

  defp unsupported! do
    raise """
    SQL Server is not wired up yet.

    DATABASE_URL selects the Ecto adapter at compile time, and the TDS adapter
    still needs the upsert and migration work tracked for the second pass.
    Unset DATABASE_URL for SQLite, or use a postgres:// or mysql:// URL.
    """
  end

  defp url_for(config_env) do
    if config_env == :test, do: test_url(), else: url()
  end

  defp test_url do
    base = System.get_env("ZTRIPWIRE_TEST_DATABASE_URL") || url()

    case base do
      nil -> nil
      base -> base |> rewrite_database(&(&1 <> "_test" <> partition_suffix())) |> URI.to_string()
    end
  end

  defp rewrite_database(url, fun) do
    uri = URI.parse(url)
    name = uri.path |> to_string() |> String.trim_leading("/")
    %{uri | path: "/" <> fun.(name)}
  end

  defp partition_suffix do
    case System.get_env("MIX_TEST_PARTITION") do
      partition when partition in [nil, ""] -> ""
      partition -> "_" <> partition
    end
  end

  defp ssl_options do
    if ssl?(), do: [ssl: true], else: []
  end

  defp ssl? do
    case System.get_env("ZTRIPWIRE_DB_SSL") do
      value when value in ["1", "true", "TRUE", "yes"] -> true
      _ -> url() |> to_string() |> String.contains?("ssl=true")
    end
  end
end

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
  db_backend: Ztripwire.Config.Database.backend(),
  repo_adapter: Ztripwire.Config.Database.adapter(),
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
