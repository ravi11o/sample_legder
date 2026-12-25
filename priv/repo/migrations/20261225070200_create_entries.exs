defmodule Ledger.Repo.Migrations.CreateEntries do
  use Ecto.Migration

  def change do
    create table(:entries) do
      add :transaction_id, references(:transactions, on_delete: :restrict), null: false
      add :account_id, references(:accounts, on_delete: :restrict), null: false
      add :direction, :string, null: false
      add :amount, :bigint, null: false
      # The account's balance right after this entry, like a bank statement line.
      add :balance_after, :bigint, null: false

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    # At most one debit and one credit per transaction.
    create unique_index(:entries, [:transaction_id, :direction])
    create index(:entries, [:account_id])

    create constraint(:entries, :direction_must_be_known,
             check: "direction IN ('debit', 'credit')"
           )

    create constraint(:entries, :amount_must_be_positive, check: "amount > 0")
  end
end
