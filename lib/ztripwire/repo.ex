defmodule Ztripwire.Repo do
  use Ecto.Repo,
    otp_app: :ztripwire,
    adapter: Ztripwire.Config.Database.adapter()

  @impl true
  def init(_type, config) do
    require_compiled_adapter!()
    require_url_matches_adapter!(config)
    require_url!(config)
    {:ok, config}
  end

  defp require_compiled_adapter! do
    compiled = __MODULE__.__adapter__()
    configured = Application.get_env(:ztripwire, :repo_adapter, compiled)

    if compiled != configured do
      raise """
      The compiled database adapter is #{inspect(compiled)}, but the current
      DATABASE_URL selects #{inspect(configured)}.

      Recompile with the new backend, for example:

          mix compile --force

      or run any database task through the Taskfile, which recompiles first.
      """
    end
  end

  defp require_url_matches_adapter!(config) do
    raw = config[:url] || System.get_env("DATABASE_URL")
    trimmed = if is_binary(raw), do: String.trim(raw), else: ""

    if trimmed != "" do
      scheme = URI.parse(trimmed).scheme |> to_string() |> String.downcase()

      url_backend =
        case scheme do
          "postgres" -> :postgres
          "postgresql" -> :postgres
          "mysql" -> :mysql
          "mysql2" -> :mysql
          _ -> nil
        end

      compiled_backend =
        case Application.get_env(:ztripwire, :repo_adapter, __MODULE__.__adapter__()) do
          Ecto.Adapters.Postgres -> :postgres
          Ecto.Adapters.MyXQL -> :mysql
          _ -> :sqlite
        end

      if url_backend != nil and url_backend != compiled_backend do
        raise """
        DATABASE_URL selects #{inspect(url_backend)}, but this release was compiled with #{inspect(compiled_backend)}.

        Rebuild with the matching backend, for example:

            ZTRIPWIRE_DB_BACKEND=postgres MIX_ENV=prod mix compile --force

        or run the database task through the Taskfile, which recompiles first.
        """
      end
    else
      :ok
    end
  end

  defp require_url!(config) do
    backend = Application.get_env(:ztripwire, :db_backend, :sqlite)

    if backend in [:postgres, :mysql] and is_nil(config[:url]) do
      raise """
      DATABASE_URL is missing, but #{backend} was compiled in as the backend.

      Set DATABASE_URL, for example postgres://user:pass@host:5432/ztripwire_dev,
      or rebuild with ZTRIPWIRE_DB_BACKEND=sqlite to use the default SQLite files.
      """
    end
  end
end
