defmodule Ztripwire.Sde.Extract do
  @files [
    "_sde.jsonl",
    "mapRegions.jsonl",
    "mapConstellations.jsonl",
    "mapSolarSystems.jsonl",
    "mapSecondarySuns.jsonl",
    "npcStations.jsonl",
    "groups.jsonl",
    "categories.jsonl",
    "types.jsonl"
  ]

  def files, do: @files

  def run(zip, dir, opts \\ []) do
    force? = Keyword.get(opts, :force, false)

    cond do
      not is_binary(zip) or not File.regular?(zip) -> {:error, {:missing_sde, zip}}
      not is_binary(dir) -> {:error, {:missing_dir, dir}}
      true -> extract_current(zip, dir, force?)
    end
  end

  def current?(dir, build) when is_binary(dir) and is_integer(build) do
    case dir_version(dir) do
      {:ok, ^build} -> files_present?(dir)
      _ -> false
    end
  end

  def current?(_, _), do: false

  def dir_version(dir) when is_binary(dir) do
    path = Path.join(dir, "_sde.jsonl")

    case File.read(path) do
      {:ok, data} -> decode_version(data)
      {:error, reason} -> {:error, reason}
    end
  end

  def dir_version(_), do: {:error, :missing_dir}

  def zip_version(zip) when is_binary(zip) do
    case :zip.unzip(String.to_charlist(zip), [:memory, {:file_list, [~c"_sde.jsonl"]}]) do
      {:ok, [{_name, data}]} -> decode_version(data)
      _ -> {:error, :invalid_version}
    end
  end

  def zip_version(_), do: {:error, :missing_sde}

  defp extract_current(zip, dir, force?) do
    with {:ok, build} <- zip_version(zip) do
      if not force? and current?(dir, build) do
        :skipped
      else
        extract(zip, dir)
      end
    end
  end

  defp extract(zip, dir) do
    File.mkdir_p!(dir)

    options = [
      {:file_list, Enum.map(@files, &String.to_charlist/1)},
      {:cwd, String.to_charlist(dir)}
    ]

    case :zip.extract(String.to_charlist(zip), options) do
      {:ok, _} -> :ok
      error -> {:error, {:extract, error}}
    end
  end

  defp files_present?(dir) do
    Enum.all?(@files, fn file -> File.regular?(Path.join(dir, file)) end)
  end

  defp decode_version(data) when is_binary(data) do
    case Jason.decode(data) do
      {:ok, %{"buildNumber" => build}} when is_integer(build) -> {:ok, build}
      _ -> {:error, :invalid_version}
    end
  end

  defp decode_version(_), do: {:error, :invalid_version}
end
