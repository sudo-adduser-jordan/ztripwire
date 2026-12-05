defmodule Ztripwire.Mapping.WormholeSignatures do
  alias Ztripwire.Mapping.Signature
  alias Ztripwire.Signatures, as: SigParser

  @default_life_length 259_200
  @placeholder_prefix "WHL"
  @sig_id_format ~r/^[A-Z]{3}-\d{3}$/

  def counterpart(target, signatures, request, character_id) do
    code = normalize_code(request[:code])

    case Enum.find(signatures, &counterpart?(&1, code)) do
      %Signature{} = existing -> {:existing, existing}
      nil -> {:create, build(target, signatures, request, code, character_id)}
    end
  end

  defp counterpart?(%Signature{site_type: "wormhole"} = signature, code) do
    SigParser.wormhole_code(signature.type_name) == code
  end

  defp counterpart?(_signature, _code), do: false

  defp build(target, signatures, request, code, character_id) do
    inserted_at = naive(request[:inserted_at])
    life_length = life_length(request)

    %{
      map_system_id: target.id,
      sig_id: sig_id(request[:sig_id], signatures),
      kind: "signature",
      site_type: "wormhole",
      type_name: code,
      life_length: life_length,
      inserted_at: inserted_at,
      expires_at: request[:expires_at] || NaiveDateTime.add(inserted_at, life_length, :second),
      source: "manual",
      created_by_id: character_id,
      updated_by_id: character_id
    }
  end

  defp normalize_code(nil), do: nil

  defp normalize_code(code) do
    case code |> to_string() |> String.trim() |> String.upcase() do
      "" -> nil
      value -> value
    end
  end

  defp sig_id(preferred, signatures) do
    ids = MapSet.new(signatures, & &1.sig_id)
    preferred = preferred |> to_string() |> String.trim() |> String.upcase()

    if Regex.match?(@sig_id_format, preferred) and not MapSet.member?(ids, preferred) do
      preferred
    else
      next_id(ids)
    end
  end

  defp next_id(ids) do
    number =
      Enum.find(1..999, fn number ->
        not MapSet.member?(ids, placeholder_id(number))
      end) || 1

    placeholder_id(number)
  end

  defp placeholder_id(number) do
    padded = number |> Integer.to_string() |> String.pad_leading(3, "0")
    "#{@placeholder_prefix}-#{padded}"
  end

  defp life_length(request) do
    case request[:life_length] do
      value when is_integer(value) and value > 0 -> value
      _ -> @default_life_length
    end
  end

  defp naive(%DateTime{} = value), do: DateTime.to_naive(value)
  defp naive(%NaiveDateTime{} = value), do: value

  defp naive(_value),
    do: DateTime.utc_now() |> DateTime.to_naive() |> NaiveDateTime.truncate(:second)
end
