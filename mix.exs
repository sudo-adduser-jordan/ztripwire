defmodule Ztripwire.MixProject do
  use Mix.Project

  def project do
    [
      app: :ztripwire,
      version: "0.0.1",
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      hex: [
        ignore_advisories: ["CVE-2026-95105", "CVE-2026-94206"]
      ],
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  def application do
    [
      mod: {Ztripwire.Application, []},
      extra_applications: [:logger, :runtime_tools] ++ os_mon(Mix.env())
    ]
  end

  defp os_mon(:dev), do: [:os_mon]
  defp os_mon(_), do: []

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:phoenix, "~> 1.8.2"},
      {:phoenix_ecto, "~> 4.5"},
      {:ecto_sql, "~> 3.14"},
      {:ecto_sqlite3, "~> 0.24"},
      {:ecto_sqlite3_extras, "~> 1.2", only: :dev},
      {:postgrex, "~> 0.23"},
      {:myxql, "~> 0.9"},
      {:ecto_psql_extras, "~> 0.8", only: :dev},
      {:ecto_mysql_extras, "~> 0.6", only: :dev},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:stream_data, "~> 1.1", only: :test},
      {:sobelow, "~> 0.13", only: [:dev, :test], runtime: false},
      {:phoenix_live_dashboard, "~> 0.9"},
      {:esbuild, "~> 0.10", runtime: Mix.env() == :dev},
      {:tailwind, "~> 0.3", runtime: Mix.env() == :dev},
      {:heroicons,
       github: "tailwindlabs/heroicons",
       tag: "v2.2.0",
       sparse: "optimized",
       app: false,
       compile: false,
       depth: 1},
      {:req, "~> 0.5"},
      {:telemetry_metrics, "~> 1.0"},
      {:gettext, "~> 1.0"},
      {:jason, "~> 1.2"},
      {:dns_cluster, "~> 0.2.0"},
      {:bandit, "~> 1.5"},
      {:ueberauth_eve_online, "~> 1.0"},
      {:jose, "~> 1.11"},
      {:cloak, "~> 1.1"},
      {:cloak_ecto, "~> 1.3"}
    ]
  end

  defp aliases do
    [
      setup: [
        "deps.get",
        "ecto.setup",
        "assets.setup",
        "assets.build"
      ],
      "ecto.setup": [
        "ecto.create",
        "ecto.migrate"
      ],
      "ecto.reset": [
        "ecto.drop",
        "ecto.setup"
      ],
      test: [
        "do ecto.create --quiet + ecto.migrate --quiet",
        "test"
      ],
      "assets.setup": [
        "tailwind.install --if-missing",
        "esbuild.install --if-missing"
      ],
      "assets.build": [
        "cmd --cd assets npm ci",
        "compile",
        "tailwind ztripwire",
        "esbuild ztripwire"
      ],
      "assets.deploy": [
        "cmd --cd assets npm ci",
        "tailwind ztripwire --minify",
        "esbuild ztripwire --minify",
        "phx.digest"
      ],
      precommit: [
        "compile --warnings-as-errors",
        "deps.unlock --unused",
        "format",
        "test"
      ]
    ]
  end
end
