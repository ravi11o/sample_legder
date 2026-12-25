defmodule Ledger.Banking.Account do
  @moduledoc """
  Holds a balance in paise. Each user has one; a single system account
  represents money outside the ledger, and is where deposits come from.
  """
  use Ecto.Schema

  schema "accounts" do
    field :name, :string
    field :type, Ecto.Enum, values: [:user, :system]
    field :balance, :integer, default: 0
    belongs_to :user, Ledger.Accounts.User

    timestamps(type: :utc_datetime_usec)
  end
end
