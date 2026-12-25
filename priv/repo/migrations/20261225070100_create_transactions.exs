defmodule Ledger.Repo.Migrations.CreateTransactions do
  use Ecto.Migration

  def change do
    create table(:transactions) do
      add :type, :string, null: false
      add :amount, :bigint, null: false
      add :from_account_id, references(:accounts, on_delete: :restrict), null: false
      add :to_account_id, references(:accounts, on_delete: :restrict), null: false
      add :initiated_by_id, references(:users, on_delete: :restrict), null: false
      add :description, :string
      add :idempotency_key, :uuid, null: false
      add :refund_of_id, references(:transactions, on_delete: :restrict)

      # No updated_at: a transaction never changes.
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    # The same submission can be recorded only once per user.
    create unique_index(:transactions, [:initiated_by_id, :idempotency_key])
    # A transfer can be refunded only once.
    create unique_index(:transactions, [:refund_of_id])
    create index(:transactions, [:from_account_id])
    create index(:transactions, [:to_account_id])

    create constraint(:transactions, :type_must_be_known,
             check: "type IN ('deposit', 'transfer', 'refund')"
           )

    create constraint(:transactions, :amount_must_be_positive, check: "amount > 0")

    create constraint(:transactions, :accounts_must_differ,
             check: "from_account_id <> to_account_id"
           )

    create constraint(:transactions, :refund_must_reference_original,
             check: "(type = 'refund') = (refund_of_id IS NOT NULL)"
           )
  end
end
