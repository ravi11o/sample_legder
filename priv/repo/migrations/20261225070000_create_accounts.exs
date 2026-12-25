defmodule Ledger.Repo.Migrations.CreateAccounts do
  use Ecto.Migration

  def change do
    create table(:accounts) do
      # :restrict, because deleting a user must never erase financial history.
      add :user_id, references(:users, on_delete: :restrict)
      add :name, :string, null: false
      add :type, :string, null: false
      # Whole paise. Integers are exact; floats are not.
      add :balance, :bigint, null: false, default: 0

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:accounts, [:user_id])

    # At most one system account.
    create unique_index(:accounts, [:type],
             where: "type = 'system'",
             name: :accounts_single_system_index
           )

    create constraint(:accounts, :type_must_be_known, check: "type IN ('user', 'system')")

    # User accounts have an owner; the system account does not.
    create constraint(:accounts, :owner_matches_type,
             check: "(type = 'system') = (user_id IS NULL)"
           )

    # The last line of defence against overspending. The system account may go
    # negative: it is the "outside world" that deposits come from.
    create constraint(:accounts, :balance_must_not_be_negative,
             check: "type = 'system' OR balance >= 0"
           )

    # The app cannot work without this row, so it is created here, not in seeds.
    execute(
      """
      INSERT INTO accounts (name, type, balance, inserted_at, updated_at)
      VALUES ('External funds', 'system', 0, now(), now())
      """,
      "DELETE FROM accounts WHERE type = 'system'"
    )
  end
end
