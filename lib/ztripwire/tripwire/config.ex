defmodule Ztripwire.Tripwire.Config do
  @app :ztripwire
  @key :client

  def enabled?, do: flag(:enabled, false)

  def allow_http?, do: flag(:allow_http, false)

  def read_only?, do: flag(:read_only, true)

  def poll_ms, do: positive_integer(:poll_ms, 3_000)

  def req_options, do: get(:req_options, [])

  def allowed_hosts do
    @app
    |> Application.get_env(@key, [])
    |> Keyword.get(:allowed_hosts, [])
    |> List.wrap()
    |> Enum.map(&(&1 |> to_string() |> String.trim() |> String.downcase()))
    |> Enum.reject(&(&1 == ""))
  end

  def summary do
    %{
      enabled: enabled?(),
      allowed_hosts: allowed_hosts(),
      allow_http: allow_http?(),
      poll_ms: poll_ms(),
      read_only: read_only?()
    }
  end

  defp flag(key, default) do
    get(key, default) in [true, "true", "1", "yes", "on"]
  end

  defp positive_integer(key, default) do
    case get(key, default) do
      value when is_integer(value) and value > 0 -> value
      _ -> default
    end
  end

  defp get(key, default) do
    @app
    |> Application.get_env(@key, [])
    |> Keyword.get(key, default)
  end
end
