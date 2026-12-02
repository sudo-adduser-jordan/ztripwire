defmodule Ztripwire.Release do
  @app :ztripwire

  def migrate do
    with_repo(fn repo ->
      path = Application.app_dir(@app, "priv/repo/migrations")

      case Ecto.Migrator.run(repo, path, :up, all: true) do
        [] -> IO.puts("database is already up to date")
        versions -> IO.puts("migrated #{Enum.map_join(versions, ", ", &Integer.to_string/1)}")
      end
    end)
  end

  def backfill_system_data do
    with_repo(fn _repo ->
      updated = Ztripwire.Mapping.SystemData.backfill(false)
      IO.puts("Filled class, effect and statics on #{updated} map systems")
    end)
  end

  def sync_sde do
    with_repo(fn _repo ->
      case Ztripwire.Sde.Sync.run([]) do
        :ok ->
          IO.puts("SDE tables synced")

        :skipped ->
          IO.puts("SDE data is already current")

        {:ok, stats} ->
          IO.puts("SDE dry run: #{inspect(stats)}")

        {:error, reason} ->
          raise "SDE sync failed: #{inspect(reason)}"
      end
    end)
  end

  defp with_repo(fun) do
    _ = Application.load(@app)
    [repo] = Application.fetch_env!(@app, :ecto_repos)

    {:ok, result, _started} = Ecto.Migrator.with_repo(repo, fun)
    result
  end
end
