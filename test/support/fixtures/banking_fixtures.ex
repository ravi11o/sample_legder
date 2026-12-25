defmodule Ledger.BankingFixtures do
  @moduledoc "Test helpers for the `Ledger.Banking` context."
  alias Ledger.Banking

  def key, do: Ecto.UUID.generate()

  def deposit_fixture(scope, amount) do
    {:ok, transaction} = Banking.deposit(scope, %{"amount" => amount, "idempotency_key" => key()})
    transaction
  end

  def transfer_params(recipient, amount, attrs \\ %{}) do
    Enum.into(attrs, %{
      "recipient_email" => recipient.user.email,
      "amount" => amount,
      "idempotency_key" => key()
    })
  end

  def balance(scope), do: Banking.get_account!(scope).balance
end
