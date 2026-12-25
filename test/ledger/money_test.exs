defmodule Ledger.MoneyTest do
  use ExUnit.Case, async: true
  doctest Ledger.Money
  alias Ledger.Money

  test "parses valid amounts exactly" do
    for {text, paise} <- [
          {"0.1", 10},
          {" 5 ", 500},
          {"1,000", 100_000},
          {"1,00,000.05", 10_000_005}
        ] do
      assert Money.parse(text) == {:ok, paise}
    end
  end

  test "rejects anything ambiguous" do
    for text <- [
          "",
          "-5",
          "1.234",
          "1,5",
          "1e5",
          "abc",
          ".5",
          "5.",
          nil,
          String.duplicate("9", 31)
        ] do
      assert Money.parse(text) == :error
    end
  end

  test "formats with Indian grouping" do
    assert Money.format(0) == "₹0.00"
    assert Money.format(99_999) == "₹999.99"
    assert Money.format(100_000) == "₹1,000.00"
    assert Money.format(1_000_000_000) == "₹1,00,00,000.00"
    assert Money.format(-5) == "-₹0.05"
  end
end
