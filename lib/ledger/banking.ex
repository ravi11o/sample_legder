defmodule Ledger.Banking do
  @moduledoc """
  The public API for accounts and money. LiveViews call this module and never
  touch the database directly.

  Functions take the current `Scope` first, so the paying account always comes
  from the login session and never from form input.
  """
  import Ecto.Query

  alias Ecto.Changeset
  alias Ledger.Accounts.{Scope, User}
  alias Ledger.Banking.{Account, DepositRequest, Posting, Transaction, TransferRequest}
  alias Ledger.{Money, Repo}

  @page_size 20
  @max_id 9_223_372_036_854_775_807

  ## Accounts

  @doc "Creates a user's account. Called inside the sign-up database transaction."
  def create_account(%User{} = user) do
    Repo.insert(%Account{user_id: user.id, name: "Main account", type: :user})
  end

  def get_account!(%Scope{user: user}), do: Repo.get_by!(Account, user_id: user.id)

  ## Moving money

  @doc "Adds simulated money from the system account."
  def deposit(%Scope{} = scope, params) do
    with {:ok, request} <- validate(DepositRequest.changeset(params)) do
      {:ok, amount} = Money.parse(request.amount)
      system = Repo.get_by!(Account, type: :system)

      %{
        type: :deposit,
        amount: amount,
        from_account_id: system.id,
        to_account_id: get_account!(scope).id,
        initiated_by_id: scope.user.id,
        description: "Added money",
        idempotency_key: request.idempotency_key
      }
      |> post_and_notify()
    end
  end

  @doc """
  Sends money to another user by email.

  Problems the user can fix come back as a changeset, so the form can show them
  next to the right field. `:busy` and `:idempotency_conflict` come back as is.
  """
  def transfer(%Scope{} = scope, params) do
    changeset = TransferRequest.changeset(params)

    with {:ok, request} <- validate(changeset),
         {:ok, amount} = Money.parse(request.amount),
         sender = get_account!(scope),
         {:ok, recipient} <- find_recipient(request.recipient_email, sender) do
      %{
        type: :transfer,
        amount: amount,
        from_account_id: sender.id,
        to_account_id: recipient.id,
        initiated_by_id: scope.user.id,
        description: request.description,
        idempotency_key: request.idempotency_key
      }
      |> post_and_notify()
    end
    |> case do
      {:error, :unknown_recipient} ->
        field_error(changeset, :recipient_email, "has no account here")

      {:error, :self_transfer} ->
        field_error(changeset, :recipient_email, "can't be your own")

      {:error, :insufficient_funds} ->
        field_error(changeset, :amount, "is more than your balance")

      other ->
        other
    end
  end

  @doc """
  Returns a received transfer to its sender, in full and only once.

  Only the recipient may do this. Otherwise senders could take payments back.
  """
  def refund(%Scope{} = scope, transaction_id) do
    account = get_account!(scope)

    case get_transaction(scope, transaction_id) do
      nil ->
        {:error, :not_found}

      %Transaction{type: :transfer, to_account_id: to_id} = original when to_id == account.id ->
        %{
          type: :refund,
          amount: original.amount,
          from_account_id: original.to_account_id,
          to_account_id: original.from_account_id,
          initiated_by_id: scope.user.id,
          description: "Refund of ##{original.id}",
          idempotency_key: Ecto.UUID.generate(),
          refund_of_id: original.id
        }
        |> post_and_notify()

      _ ->
        {:error, :not_refundable}
    end
  end

  def error_message(:busy), do: "The account is busy. Nothing was charged, please try again."

  def error_message(:idempotency_conflict),
    do:
      "This form was already submitted with other details. Check your history, then start again."

  def error_message(:insufficient_funds), do: "Your balance is too low for this refund."
  def error_message(:already_refunded), do: "This transfer was already refunded."
  def error_message(:not_refundable), do: "You can only refund transfers you received."
  def error_message(:not_found), do: "Transaction not found."

  ## Reading history

  @doc """
  One page of the user's transactions, newest first.

  Options: `:direction` (`:all`, `:in` or `:out`), `:page`, `:page_size`.
  Returns `{transactions, more?}`.
  """
  def list_transactions(%Scope{} = scope, opts \\ []) do
    account = get_account!(scope)
    page = Keyword.get(opts, :page, 1)
    size = Keyword.get(opts, :page_size, @page_size)

    # Fetch one extra row to learn whether there is a next page.
    rows =
      Transaction
      |> filter_direction(account.id, Keyword.get(opts, :direction, :all))
      |> order_by(desc: :id)
      |> limit(^(size + 1))
      |> offset(^((page - 1) * size))
      |> preload(from_account: :user, to_account: :user)
      |> Repo.all()

    {Enum.take(rows, size), length(rows) > size}
  end

  defp filter_direction(query, id, :in), do: where(query, [t], t.to_account_id == ^id)
  defp filter_direction(query, id, :out), do: where(query, [t], t.from_account_id == ^id)

  defp filter_direction(query, id, :all),
    do: where(query, [t], t.from_account_id == ^id or t.to_account_id == ^id)

  @doc "Gets a transaction, or `nil` if it doesn't exist or the user isn't part of it."
  def get_transaction(%Scope{} = scope, id) do
    account = get_account!(scope)

    with {:ok, id} when id in 1..@max_id <- Ecto.Type.cast(:integer, id) do
      Transaction
      |> filter_direction(account.id, :all)
      |> preload([:refund, from_account: :user, to_account: :user, entries: [account: :user]])
      |> Repo.get(id)
    else
      _ -> nil
    end
  end

  ## Live updates

  def subscribe(%Scope{user: user}),
    do: Phoenix.PubSub.subscribe(Ledger.PubSub, topic(user.id))

  defp topic(user_id), do: "banking:user:#{user_id}"

  # Runs after the commit, so no one is ever told about money that rolled back.
  defp post_and_notify(attrs) do
    case Posting.post(attrs) do
      {:ok, {:created, transaction}} ->
        notify(transaction)
        {:ok, transaction}

      {:ok, {:replayed, transaction}} ->
        {:ok, transaction}

      error ->
        error
    end
  end

  defp notify(transaction) do
    ids = [transaction.from_account_id, transaction.to_account_id]

    for user_id <-
          Repo.all(from a in Account, where: a.id in ^ids and a.type == :user, select: a.user_id) do
      Phoenix.PubSub.broadcast(Ledger.PubSub, topic(user_id), {:transaction_posted, transaction})
    end
  end

  ## Helpers

  defp find_recipient(email, sender) do
    query = from a in Account, join: u in assoc(a, :user), where: u.email == ^email

    case Repo.one(query) do
      nil -> {:error, :unknown_recipient}
      %{id: id} when id == sender.id -> {:error, :self_transfer}
      account -> {:ok, account}
    end
  end

  defp validate(changeset), do: Changeset.apply_action(changeset, :insert)

  defp field_error(changeset, field, message),
    do: {:error, changeset |> Changeset.add_error(field, message) |> Map.put(:action, :insert)}
end
