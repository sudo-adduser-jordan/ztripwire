defmodule Ztripwire.EctoTypes.List do
  use Ecto.ParameterizedType

  @storage_key "values"

  @impl true
  def init(opts), do: %{inner: Keyword.get(opts, :inner, :string)}

  @impl true
  def type(_params), do: :map

  @impl true
  def cast(nil, _params), do: {:ok, nil}

  def cast(values, %{inner: inner}) when is_list(values) do
    values
    |> Enum.reduce_while({:ok, []}, fn value, {:ok, acc} ->
      case Ecto.Type.cast(inner, value) do
        {:ok, cast} -> {:cont, {:ok, [cast | acc]}}
        :error -> {:halt, :error}
      end
    end)
    |> case do
      {:ok, cast} -> {:ok, Enum.reverse(cast)}
      :error -> :error
    end
  end

  def cast(_values, _params), do: :error

  @impl true
  def load(nil, _loader, _params), do: {:ok, nil}
  def load(%{@storage_key => values}, _loader, _params) when is_list(values), do: {:ok, values}
  def load(values, _loader, _params) when is_list(values), do: {:ok, values}
  def load(_values, _loader, _params), do: :error

  @impl true
  def dump(nil, _dumper, _params), do: {:ok, nil}
  def dump(values, _dumper, _params) when is_list(values), do: {:ok, %{@storage_key => values}}
  def dump(_values, _dumper, _params), do: :error

  @impl true
  def equal?(value, value, _params), do: true
  def equal?(_left, _right, _params), do: false
end
