defmodule ZtripwireWeb.FormHelpers do
  def present(nil), do: nil
  def present(""), do: nil

  def present(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  def present(value), do: value

  def custom_ship_name(name) do
    case present(name) do
      "/" -> nil
      other -> other
    end
  end

  def parse_id(id) when is_integer(id), do: id

  def parse_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {value, ""} -> value
      _ -> nil
    end
  end

  def parse_id(_id), do: nil

  def changeset_errors(changeset) do
    Enum.map(changeset.errors, fn {field, {message, _}} -> "#{field} #{message}" end)
  end

  def changeset_message(changeset) do
    changeset |> changeset_errors() |> Enum.join(", ")
  end
end
