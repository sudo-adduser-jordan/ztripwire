defmodule Mix.Tasks.Ztripwire.SyncSde do
  use Mix.Task

  @shortdoc "Load EVE static data into the sde_* tables"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.start")

    {opts, _, _} =
      OptionParser.parse(args,
        strict: [sde: :string, force: :boolean, strategy: :string, dry_run: :boolean]
      )

    opts =
      case Keyword.get(opts, :strategy) do
        nil -> opts
        strategy -> Keyword.put(opts, :strategy, String.to_atom(strategy))
      end

    case Ztripwire.Sde.Sync.run(opts) do
      :ok ->
        Mix.shell().info("SDE tables synced")

      :skipped ->
        Mix.shell().info("SDE data is already current")

      {:ok, stats} ->
        Mix.shell().info("SDE dry run: #{inspect(stats)}")

      {:error, reason} ->
        Mix.raise("SDE sync failed: #{inspect(reason)}")
    end
  end
end
