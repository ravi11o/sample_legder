defmodule Ledger.Repo.Migrations.AddLedgerImmutability do
  use Ecto.Migration

  def up do
    execute """
    CREATE FUNCTION ledger_reject_change() RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION '% rows are immutable; post a refund instead', TG_TABLE_NAME;
    END;
    $$ LANGUAGE plpgsql
    """

    for table <- ~w(transactions entries) do
      execute """
      CREATE TRIGGER #{table}_immutable
      BEFORE UPDATE OR DELETE ON #{table}
      FOR EACH ROW EXECUTE FUNCTION ledger_reject_change()
      """
    end
  end

  def down do
    for table <- ~w(transactions entries) do
      execute "DROP TRIGGER #{table}_immutable ON #{table}"
    end

    execute "DROP FUNCTION ledger_reject_change()"
  end
end
