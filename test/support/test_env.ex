defmodule Ztripwire.TestEnv do
  import ExUnit.Callbacks, only: [on_exit: 1]

  def with_env(vars, fun) when is_list(vars) or is_map(vars) do
    vars = Map.new(vars)
    previous = Map.new(vars, fn {name, _value} -> {name, System.get_env(name)} end)
    apply_env(vars)

    try do
      fun.()
    after
      apply_env(previous)
    end
  end

  def put_env(name, value) do
    previous = System.get_env(name)
    apply_env(%{name => value})
    on_exit(fn -> apply_env(%{name => previous}) end)
    :ok
  end

  def put_app_env(app, key, value) do
    previous = Application.get_env(app, key)
    Application.put_env(app, key, value)

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(app, key)
      else
        Application.put_env(app, key, previous)
      end
    end)

    :ok
  end

  defp apply_env(vars) do
    Enum.each(vars, fn
      {name, nil} -> System.delete_env(name)
      {name, value} -> System.put_env(name, to_string(value))
    end)
  end
end
