defmodule Ledger.Money do
  @moduledoc """
  Converts between what people type ("120.50") and what we store (12050 paise).

  No floats are used anywhere: `0.1 + 0.2` is not exactly `0.3` in floating point.
  """

  # Plain digits, or digits with sensible comma grouping (1,000 or 1,00,000),
  # followed by at most two decimals. "1,5" is rejected, not read as 15.
  @pattern ~r/\A(\d+|\d{1,3}(?:,\d{2,3})*,\d{3})(?:\.(\d{1,2}))?\z/

  @doc """
      iex> Ledger.Money.parse("120.50")
      {:ok, 12050}
      iex> Ledger.Money.parse("1.234")
      :error
  """
  def parse(text) when is_binary(text) and byte_size(text) <= 30 do
    case Regex.run(@pattern, String.trim(text), capture: :all_but_first) do
      [rupees] -> {:ok, to_paise(rupees, "00")}
      [rupees, paise] -> {:ok, to_paise(rupees, String.pad_trailing(paise, 2, "0"))}
      nil -> :error
    end
  end

  def parse(_), do: :error

  defp to_paise(rupees, paise) do
    rupees = rupees |> String.replace(",", "") |> String.to_integer()
    rupees * 100 + String.to_integer(paise)
  end

  @doc """
  Formats paise with Indian digit grouping.

      iex> Ledger.Money.format(12345678)
      "₹1,23,456.78"
  """
  def format(paise) when is_integer(paise) do
    sign = if paise < 0, do: "-", else: ""
    paise = abs(paise)
    decimals = paise |> rem(100) |> Integer.to_string() |> String.pad_leading(2, "0")
    "#{sign}₹#{paise |> div(100) |> Integer.to_string() |> group()}.#{decimals}"
  end

  # The last three digits form one group; the rest are grouped in twos.
  defp group(digits) when byte_size(digits) <= 3, do: digits

  defp group(digits) do
    {head, tail} = String.split_at(digits, -3)

    head =
      head
      |> String.reverse()
      |> String.to_charlist()
      |> Enum.chunk_every(2)
      |> Enum.join(",")
      |> String.reverse()

    head <> "," <> tail
  end
end
