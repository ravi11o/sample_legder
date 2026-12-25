defmodule Ledger.Banking.DepositRequest do
  @moduledoc "Validates the Add money form. Not a database table."
  use Ecto.Schema
  import Ecto.Changeset
  alias Ledger.Banking.Amount

  @primary_key false
  embedded_schema do
    field :amount, :string
    field :idempotency_key, Ecto.UUID
  end

  def changeset(params) do
    %__MODULE__{}
    |> cast(params, [:amount, :idempotency_key])
    |> validate_required([:amount, :idempotency_key])
    |> Amount.validate()
  end
end
