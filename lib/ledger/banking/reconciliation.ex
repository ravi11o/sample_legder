defmodule Ledger.Banking.Reconciliation do
  @moduledoc """
  Audits the ledger independently of the code that writes it.

  `accounts.balance` is stored for speed, but the entries are the source of
  truth, so the two must always agree.
  """
  alias Ledger.Repo

  @doc "Returns IDs that fail each check. Both lists are empty when all is well."
  def run do
    %{
      unbalanced_transactions: ids(unbalanced_transactions()),
      mismatched_accounts: ids(mismatched_accounts())
    }
  end

  def ok?(result), do: Enum.all?(result, fn {_check, ids} -> ids == [] end)

  defp ids(sql), do: Repo.query!(sql).rows |> List.flatten()

  # Each transaction needs exactly one debit from the sender and one credit to
  # the recipient, both for the full amount.
  defp unbalanced_transactions do
    """
    SELECT t.id
    FROM transactions t
    LEFT JOIN entries e ON e.transaction_id = t.id
    GROUP BY t.id
    HAVING count(e.id) <> 2
        OR count(*) FILTER (WHERE e.direction = 'debit' AND e.amount = t.amount
                              AND e.account_id = t.from_account_id) <> 1
        OR count(*) FILTER (WHERE e.direction = 'credit' AND e.amount = t.amount
                              AND e.account_id = t.to_account_id) <> 1
    ORDER BY t.id
    """
  end

  defp mismatched_accounts do
    """
    SELECT a.id
    FROM accounts a
    LEFT JOIN entries e ON e.account_id = a.id
    GROUP BY a.id
    HAVING a.balance <> coalesce(
      sum(CASE e.direction WHEN 'credit' THEN e.amount ELSE -e.amount END), 0)
    ORDER BY a.id
    """
  end
end
