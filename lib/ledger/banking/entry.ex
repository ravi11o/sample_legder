defmodule Ledger.Banking.Entry do
  @moduledoc """
  One side of a transaction. A debit lowers an account's balance and a credit
  raises it, so every transaction has one of each for the same amount.
  """
  use Ecto.Schema

  schema "entries" do
    field :direction, Ecto.Enum, values: [:debit, :credit]
    field :amount, :integer
    field :balance_after, :integer

    belongs_to :transaction, Ledger.Banking.Transaction
    belongs_to :account, Ledger.Banking.Account

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
