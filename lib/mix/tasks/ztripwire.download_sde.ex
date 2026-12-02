defmodule Mix.Tasks.Ztripwire.DownloadSde do
  use Mix.Task

  @shortdoc "Download the pinned EVE static data archive into priv/sde"

  @url "https://developers.eveonline.com/static-data/tranquility/eve-online-static-data-3754864-jsonl.zip"
  @sha256 "8f0a1e2f486aa064718bc3a912af91dbd0f4734c322f3c246a8193dd2fd2d7ef"
  @archive "eve-online-static-data-latest-jsonl.zip"
  @chunk 4_194_304

  @impl Mix.Task
  def run(args) do
    {opts, _, _} =
      OptionParser.parse(args,
        strict: [url: :string, sha256: :string, output: :string, force: :boolean]
      )

    url = Keyword.get(opts, :url, @url)
    expected = Keyword.get(opts, :sha256, @sha256)
    output = Keyword.get(opts, :output, Path.join("priv/sde", @archive)) |> Path.expand()

    if not Keyword.get(opts, :force, false) and digest(output) == expected do
      Mix.shell().info("#{output} is already up to date")
    else
      {:ok, _apps} = Application.ensure_all_started(:req)
      fetch(url, expected, output)
    end
  end

  defp fetch(url, expected, output) do
    partial = output <> ".part"

    File.mkdir_p!(Path.dirname(output))
    File.rm(partial)
    Mix.shell().info("downloading #{url}")

    Req.get!(url,
      into: File.stream!(partial),
      receive_timeout: 600_000,
      connect_options: [timeout: 30_000]
    )

    case digest(partial) do
      ^expected ->
        File.rename!(partial, output)
        Mix.shell().info("saved #{output}")

      actual ->
        File.rm(partial)
        Mix.raise("checksum mismatch for #{url}: expected #{expected}, got #{inspect(actual)}")
    end
  end

  defp digest(path) do
    case File.open(path, [:read, :binary], &hash/1) do
      {:ok, hex} -> hex
      {:error, :enoent} -> nil
      {:error, reason} -> Mix.raise("could not read #{path}: #{:file.format_error(reason)}")
    end
  end

  defp hash(io) do
    io
    |> IO.binstream(@chunk)
    |> Enum.reduce(:crypto.hash_init(:sha256), &:crypto.hash_update(&2, &1))
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end
end
