defmodule Ledger.Banking.Amount do
  @moduledoc "The amount rules shared by the deposit and transfer forms."
  import Ecto.Changeset
  alias Ledger.Money

  # ₹1,00,00,000 per transaction, in paise.
  @max 1_000_000_000

  def validate(changeset) do
    validate_change(changeset, :amount, fn :amount, text ->
      case Money.parse(text) do
        {:ok, 0} -> [amount: "must be more than zero"]
        {:ok, paise} when paise > @max -> [amount: "must be at most #{Money.format(@max)}"]
        {:ok, _} -> []
        :error -> [amount: "must be a number like 120.50"]
      end
    end)
  end
end
