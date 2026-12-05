defmodule Ztripwire.LogCase do
  import ExUnit.Callbacks, only: [on_exit: 1]

  def sandbox(service, opts \\ []) do
    base = Path.join(System.tmp_dir!(), "ztripwire-log-#{:erlang.unique_integer([:positive])}")
    test_path = Path.join(base, "test")
    error_path = Path.join(base, "errors")

    Ztripwire.TestEnv.put_app_env(:ztripwire, Ztripwire.Log,
      service: service,
      sample_rate: Keyword.get(opts, :sample_rate, 1.0),
      retention_days: 14,
      test_path: test_path,
      error_path: error_path
    )

    on_exit(fn -> File.rm_rf!(base) end)

    {:ok, %{test_path: test_path, error_path: error_path}}
  end

  def read_events(dir) do
    dir
    |> Path.join("*.jsonl")
    |> Path.wildcard()
    |> Enum.flat_map(fn file ->
      file
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.map(&Jason.decode!/1)
    end)
  end
end
