defmodule Ledger.Banking.Posting do
  @moduledoc """
  The only place that moves money. Deposits, transfers and refunds all go
  through `post/1`, so they all get the same guarantees:

    * **All or nothing.** Everything runs in one database transaction. An
      `{:error, _}` or an exception at any step undoes every earlier step.
    * **One at a time per account.** Both account rows are locked first. Another
      posting that touches either account waits until this one commits.
    * **No deadlocks between postings.** Locks are always taken in ascending ID
      order, so A→B and B→A both start with the same row.
    * **No duplicates.** A repeated idempotency key returns the first result.
  """
  import Ecto.Query

  alias Ledger.Banking.{Account, Entry, Transaction}
  alias Ledger.Repo

  # What must match for a repeated key to count as the same request.
  @request_fields [:type, :amount, :from_account_id, :to_account_id, :description, :refund_of_id]

  @doc """
  Records a movement of money.

  Returns `{:ok, {:created, transaction}}`, or `{:ok, {:replayed, transaction}}`
  when this request was already recorded. Errors: `:insufficient_funds`,
  `:already_refunded`, `:idempotency_conflict`, `:busy`.
  """
  def post(%{amount: amount} = attrs) when is_integer(amount) and amount > 0 do
    Repo.transact(fn ->
      set_lock_timeout()
      accounts = lock_accounts([attrs.from_account_id, attrs.to_account_id])
      from = Map.fetch!(accounts, attrs.from_account_id)
      to = Map.fetch!(accounts, attrs.to_account_id)

      # These checks come after locking, so they see the latest committed data.
      case find_previous(attrs) do
        nil -> create(attrs, from, to)
        previous -> replay(previous, attrs)
      end
    end)
  rescue
    error in Postgrex.Error ->
      # Postgres gave up waiting. Nothing was saved, so retrying is safe.
      if error.postgres[:code] in [:lock_not_available, :deadlock_detected] do
        {:error, :busy}
      else
        reraise error, __STACKTRACE__
      end
  end

  # SET LOCAL lasts only until this transaction ends. The value is an integer
  # from our own config, so building the string is safe.
  defp set_lock_timeout do
    ms = Application.fetch_env!(:ledger, :lock_timeout_ms)
    Repo.query!("SET LOCAL lock_timeout = #{ms}")
  end

  defp lock_accounts(ids) do
    from(a in Account, where: a.id in ^ids, order_by: [asc: a.id], lock: "FOR UPDATE")
    |> Repo.all()
    |> Map.new(&{&1.id, &1})
  end

  defp find_previous(attrs) do
    Repo.get_by(Transaction,
      initiated_by_id: attrs.initiated_by_id,
      idempotency_key: attrs.idempotency_key
    )
  end

  defp replay(previous, attrs) do
    if Enum.all?(@request_fields, &(Map.get(previous, &1) == Map.get(attrs, &1))) do
      {:ok, {:replayed, previous}}
    else
      {:error, :idempotency_conflict}
    end
  end

  defp create(attrs, from, to) do
    with :ok <- check_not_refunded(attrs),
         :ok <- check_funds(from, attrs.amount),
         {:ok, transaction} <- insert_transaction(attrs) do
      record(transaction, from, :debit, from.balance - attrs.amount)
      record(transaction, to, :credit, to.balance + attrs.amount)
      {:ok, {:created, transaction}}
    end
  end

  defp check_not_refunded(%{refund_of_id: id}) when not is_nil(id) do
    if Repo.exists?(from t in Transaction, where: t.refund_of_id == ^id),
      do: {:error, :already_refunded},
      else: :ok
  end

  defp check_not_refunded(_), do: :ok

  defp check_funds(%Account{type: :system}, _amount), do: :ok
  defp check_funds(%Account{balance: balance}, amount) when balance >= amount, do: :ok
  defp check_funds(_, _), do: {:error, :insufficient_funds}

  defp insert_transaction(attrs) do
    case attrs |> Transaction.changeset() |> Repo.insert() do
      {:ok, transaction} ->
        {:ok, transaction}

      # Reachable only if one key is used at the same moment for two different
      # pairs of accounts, where the row locks do not overlap.
      {:error, changeset} ->
        if Keyword.has_key?(changeset.errors, :refund_of_id),
          do: {:error, :already_refunded},
          else: {:error, :idempotency_conflict}
    end
  end

  # The bang functions raise on failure, which rolls back the whole posting.
  defp record(transaction, account, direction, new_balance) do
    Repo.insert!(%Entry{
      transaction_id: transaction.id,
      account_id: account.id,
      direction: direction,
      amount: transaction.amount,
      balance_after: new_balance
    })

    account |> Ecto.Changeset.change(balance: new_balance) |> Repo.update!()
  end
end
