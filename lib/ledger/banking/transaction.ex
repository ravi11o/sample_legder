defmodule Ledger.Banking.Transaction do
  @moduledoc "One movement of money between two accounts. Never updated or deleted."
  use Ecto.Schema
  import Ecto.Changeset

  alias Ledger.Banking.{Account, Entry}

  schema "transactions" do
    field :type, Ecto.Enum, values: [:deposit, :transfer, :refund]
    field :amount, :integer
    field :description, :string
    field :idempotency_key, Ecto.UUID

    belongs_to :from_account, Account
    belongs_to :to_account, Account
    belongs_to :initiated_by, Ledger.Accounts.User
    belongs_to :refund_of, __MODULE__
    has_one :refund, __MODULE__, foreign_key: :refund_of_id
    has_many :entries, Entry

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @doc "Only trusted, server-built attributes are passed here, never raw form params."
  def changeset(attrs) do
    %__MODULE__{}
    |> change(attrs)
    |> unique_constraint(:idempotency_key,
      name: :transactions_initiated_by_id_idempotency_key_index
    )
    |> unique_constraint(:refund_of_id)
  end
end
