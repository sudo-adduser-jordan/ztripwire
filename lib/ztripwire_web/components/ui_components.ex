defmodule ZtripwireWeb.ButtonComponents do
  use Phoenix.Component

  attr :rest, :global, include: ~w(href navigate patch method download name value disabled)
  attr :class, :any
  attr :variant, :string, values: ~w(primary)
  slot :inner_block, required: true

  def button(%{rest: rest} = assigns) do
    variants = %{"primary" => "btn-primary", nil => "btn-primary btn-soft"}

    assigns =
      assign_new(assigns, :class, fn ->
        ["btn", Map.fetch!(variants, assigns[:variant])]
      end)

    if rest[:href] || rest[:navigate] || rest[:patch] do
      ~H"""
      <.link class={@class} {@rest}>
        {render_slot(@inner_block)}
      </.link>
      """
    else
      ~H"""
      <button class={@class} {@rest}>
        {render_slot(@inner_block)}
      </button>
      """
    end
  end
end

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

  def parse_id(id) do
    case Integer.parse(to_string(id)) do
      {value, ""} -> value
      _ -> nil
    end
  end

  def changeset_errors(changeset) do
    Enum.map(changeset.errors, fn {field, {message, _}} -> "#{field} #{message}" end)
  end

  def changeset_message(changeset) do
    changeset |> changeset_errors() |> Enum.join(", ")
  end
end
