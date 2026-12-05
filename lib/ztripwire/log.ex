defmodule Ztripwire.Log do
  @levels [:info, :error]
  @default_retention_days 14

  @redacted_keys ~w(access_token authorization client_secret cookie
                    password refresh_token secret set-cookie token)

  @pretty_skip [:env, :level, :service, :timestamp]

  def new(fields \\ %{}) do
    base = %{
      timestamp: now_iso(),
      service: service_name(),
      node: node_name(),
      pid: inspect(self()),
      env: env()
    }

    Map.merge(normalize(fields), base)
  end

  def put(event, key, value) when is_map(event), do: Map.put(event, to_key(key), value)

  def merge(event, fields) when is_map(event) and is_map(fields) do
    Map.merge(event, normalize(fields))
  end

  def info(event), do: emit(:info, event)
  def error(event), do: emit(:error, event)

  def emit(level, message) when level in @levels and is_binary(message) do
    emit(level, %{message: message})
  end

  def emit(level, fields) when level in @levels and is_map(fields) do
    event =
      fields
      |> normalize()
      |> Map.put_new(:timestamp, now_iso())
      |> Map.put_new(:service, service_name())
      |> Map.put_new(:node, node_name())
      |> Map.put_new(:pid, inspect(self()))
      |> Map.put_new(:env, env())
      |> Map.put(:level, Atom.to_string(level))
      |> redact()

    if keep?(level, event) do
      append_jsonl(level, event)
      print_pretty(level, event)
    end

    {:ok, event}
  end

  def keep?(:error, _event), do: true

  def keep?(:info, event) when is_map(event) do
    has_error?(event) or slow?(event) or :rand.uniform() <= sample_rate()
  end

  def error_from(%Ecto.Changeset{} = changeset) do
    message =
      changeset.errors
      |> Enum.map_join("; ", fn {field, {message, _opts}} -> "#{field}: #{message}" end)

    %{type: "Ecto.Changeset", message: message, action: to_string(changeset.action)}
  end

  def error_from(%{__exception__: true} = exception) do
    %{type: inspect(exception.__struct__), message: Exception.message(exception)}
  end

  def error_from({code, body}) when is_integer(code) do
    %{type: "http_error", message: "status #{code}", code: code, body: summarize(body)}
  end

  def error_from(reason) when is_binary(reason), do: %{type: "message", message: reason}

  def error_from(reason) when is_atom(reason),
    do: %{type: "atom", message: Atom.to_string(reason)}

  def error_from(reason), do: %{type: "term", message: summarize(reason)}

  def redact(event) when is_map(event), do: redact_map(event)
  def redact(other), do: other

  defp redact_map(map) do
    Map.new(map, fn {key, value} ->
      if sensitive?(key) do
        {key, "[redacted]"}
      else
        {key, redact_value(value)}
      end
    end)
  end

  defp redact_value(value) when is_map(value), do: redact_map(value)
  defp redact_value(value) when is_list(value), do: Enum.map(value, &redact_value/1)
  defp redact_value(value), do: value

  defp sensitive?(key) when is_atom(key), do: sensitive?(Atom.to_string(key))
  defp sensitive?(key) when is_binary(key), do: String.downcase(key) in @redacted_keys

  defp has_error?(event) do
    present?(event[:error]) or present?(event[:reason]) or present?(event[:errors])
  end

  defp present?(nil), do: false
  defp present?([]), do: false
  defp present?(value), do: value != %{}

  defp slow?(event) do
    duration = Map.get(event, :duration_ms, 0)
    is_number(duration) and duration > 2_000
  end

  defp append_jsonl(level, event) do
    dir = log_dir(level)
    today = Date.utc_today() |> Date.to_iso8601()
    ensure_dir(dir)
    prune(dir, today)
    path = Path.join(dir, "#{today}.jsonl")
    line = Jason.encode!(event) <> "\n"

    case File.write(path, line, [:append]) do
      :ok ->
        :ok

      {:error, reason} ->
        report_write_failure(dir, reason)
    end
  end

  defp ensure_dir(dir) do
    dirs = :persistent_term.get({__MODULE__, :dirs}, MapSet.new())

    unless MapSet.member?(dirs, dir) do
      _ = File.mkdir_p(dir)
      :persistent_term.put({__MODULE__, :dirs}, MapSet.put(dirs, dir))
    end

    :ok
  end

  defp prune(dir, today) do
    key = {__MODULE__, :pruned, dir}

    unless :persistent_term.get(key, nil) == today do
      :persistent_term.put(key, today)
      cutoff = Date.add(Date.utc_today(), -retention_days())

      dir
      |> Path.join("*.jsonl")
      |> Path.wildcard()
      |> Enum.each(fn path ->
        with {:ok, date} <- Date.from_iso8601(Path.basename(path, ".jsonl")),
             :lt <- Date.compare(date, cutoff) do
          _ = File.rm(path)
        end
      end)
    end

    :ok
  end

  defp report_write_failure(dir, reason) do
    key = {__MODULE__, :write_failed, dir}

    unless :persistent_term.get(key, false) do
      :persistent_term.put(key, true)
      IO.puts(:stderr, "[Ztripwire.Log] cannot append to #{dir}: #{inspect(reason)}")
    end

    :ok
  end

  defp print_pretty(level, event) do
    {message, rest} = Map.pop(event, :message)
    timestamp = Map.get(rest, :timestamp) |> to_string()
    rest = Map.drop(rest, @pretty_skip)

    line =
      "#{dim(timestamp)} #{level_label(level)} #{bright(to_string(message))}#{format_fields(rest)}"

    IO.puts(line)
  end

  defp format_fields(fields) when map_size(fields) == 0, do: ""

  defp format_fields(fields) do
    fields
    |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
    |> Enum.map_join("", fn {key, value} ->
      " #{key_color(to_string(key))}#{dim("=")}#{value_color(value)}"
    end)
  end

  defp key_color(key), do: IO.ANSI.cyan() <> key <> IO.ANSI.reset()

  defp value_color(nil), do: IO.ANSI.red() <> "nil" <> IO.ANSI.reset()
  defp value_color(true), do: IO.ANSI.magenta() <> "true" <> IO.ANSI.reset()
  defp value_color(false), do: IO.ANSI.magenta() <> "false" <> IO.ANSI.reset()

  defp value_color(value) when is_binary(value),
    do: IO.ANSI.green() <> inspect(value) <> IO.ANSI.reset()

  defp value_color(value) when is_atom(value),
    do: IO.ANSI.blue() <> inspect(value) <> IO.ANSI.reset()

  defp value_color(value) when is_integer(value) or is_float(value),
    do: IO.ANSI.yellow() <> to_string(value) <> IO.ANSI.reset()

  defp value_color(value) when is_map(value) or is_list(value),
    do: IO.ANSI.cyan() <> inspect(value, pretty: true, limit: 20) <> IO.ANSI.reset()

  defp value_color(value), do: IO.ANSI.white() <> inspect(value) <> IO.ANSI.reset()

  defp level_label(:info), do: IO.ANSI.green() <> "INFO " <> IO.ANSI.reset()
  defp level_label(:error), do: IO.ANSI.red() <> "ERROR" <> IO.ANSI.reset()

  defp dim(text), do: IO.ANSI.faint() <> text <> IO.ANSI.reset()
  defp bright(text), do: IO.ANSI.bright() <> text <> IO.ANSI.reset()

  defp log_dir(:error), do: configured_path(:error_path, "logs/errors")
  defp log_dir(:info), do: info_path()

  defp info_path do
    config = Application.get_env(:ztripwire, Ztripwire.Log, [])
    Keyword.get(config, :info_path) || Keyword.get(config, :test_path, "logs/test")
  end

  defp configured_path(key, default) do
    :ztripwire
    |> Application.get_env(Ztripwire.Log, [])
    |> Keyword.get(key, default)
  end

  defp service_name do
    :ztripwire
    |> Application.get_env(Ztripwire.Log, [])
    |> Keyword.get(:service, "ztripwire")
  end

  defp sample_rate do
    :ztripwire
    |> Application.get_env(Ztripwire.Log, [])
    |> Keyword.get(:sample_rate, 1.0)
  end

  defp retention_days do
    :ztripwire
    |> Application.get_env(Ztripwire.Log, [])
    |> Keyword.get(:retention_days, @default_retention_days)
  end

  defp env do
    case :persistent_term.get({__MODULE__, :env}, nil) do
      nil ->
        value = build_env()
        :persistent_term.put({__MODULE__, :env}, value)
        value

      value ->
        value
    end
  end

  defp build_env do
    %{
      environment: environment(),
      version: version(),
      commit_hash: commit_hash(),
      retention_days: retention_days()
    }
  end

  defp environment do
    Application.get_env(:ztripwire, :environment, "dev") |> to_string()
  end

  defp version do
    case Application.spec(:ztripwire, :vsn) do
      nil -> "unknown"
      vsn -> to_string(vsn)
    end
  end

  defp commit_hash do
    config = Application.get_env(:ztripwire, Ztripwire.Log, [])

    case Keyword.get(config, :commit_hash) do
      nil -> system_commit_hash()
      "" -> system_commit_hash()
      value -> to_string(value)
    end
  end

  defp system_commit_hash do
    System.get_env("COMMIT_HASH") || System.get_env("GITHUB_SHA") || "unknown"
  end

  defp node_name, do: Node.self() |> Atom.to_string()

  defp now_iso, do: DateTime.utc_now() |> DateTime.to_iso8601()

  defp summarize(term), do: inspect(term, limit: 20, printable_limit: 200)

  defp normalize(fields) when is_map(fields) do
    Map.new(fields, fn {key, value} -> {to_key(key), value} end)
  end

  defp to_key(key) when is_atom(key), do: key

  defp to_key(key) when is_binary(key) do
    try do
      String.to_existing_atom(key)
    rescue
      _ -> key
    end
  end

  defp to_key(key), do: key
end
