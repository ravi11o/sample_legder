defmodule Ledger.Banking.TransferRequest do
  @moduledoc "Validates the Send money form. Not a database table."
  use Ecto.Schema
  import Ecto.Changeset
  alias Ledger.Banking.Amount

  @primary_key false
  embedded_schema do
    field :recipient_email, :string
    field :amount, :string
    field :description, :string
    field :idempotency_key, Ecto.UUID
  end

  def changeset(params) do
    %__MODULE__{}
    |> cast(params, [:recipient_email, :amount, :description, :idempotency_key])
    |> validate_required([:recipient_email, :amount, :idempotency_key])
    |> update_change(:recipient_email, &String.trim/1)
    |> validate_format(:recipient_email, ~r/^[^@,;\s]+@[^@,;\s]+$/,
      message: "is not a valid email"
    )
    |> validate_length(:recipient_email, max: 160)
    |> validate_length(:description, max: 140)
    |> Amount.validate()
  end
end
