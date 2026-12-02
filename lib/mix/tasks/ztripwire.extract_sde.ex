defmodule Mix.Tasks.Ztripwire.ExtractSde do
  use Mix.Task

  @shortdoc "Extract SDE JSONL files into priv/sde/extracted"

  @impl Mix.Task
  def run(args) do
    {opts, _, _} =
      OptionParser.parse(args, strict: [sde: :string, dir: :string, force: :boolean])

    zip = Keyword.get(opts, :sde, Path.expand("priv/sde/eve-online-static-data-latest-jsonl.zip"))
    dir = Keyword.get(opts, :dir, Path.expand("priv/sde/extracted"))
    force? = Keyword.get(opts, :force, false)

    case Ztripwire.Sde.Extract.run(zip, dir, force: force?) do
      :ok -> Mix.shell().info("extracted SDE to #{dir}")
      :skipped -> Mix.shell().info("SDE files already current in #{dir}")
      {:error, reason} -> Mix.raise("SDE extract failed: #{inspect(reason)}")
    end
  end
end
