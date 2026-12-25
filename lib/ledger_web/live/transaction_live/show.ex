defmodule LedgerWeb.TransactionLive.Show do
  @moduledoc "One transaction with its debit and credit, and a refund button when allowed."
  use LedgerWeb, :live_view

  import LedgerWeb.LedgerComponents
  alias Ledger.{Banking, Money}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope

    case Banking.get_transaction(scope, id) do
      # Same message whether it is missing or someone else's, to reveal nothing.
      nil ->
        {:ok,
         socket
         |> put_flash(:error, Banking.error_message(:not_found))
         |> push_navigate(to: ~p"/transactions")}

      transaction ->
        if connected?(socket), do: Banking.subscribe(scope)

        {:ok,
         assign(socket,
           page_title: "Transaction ##{transaction.id}",
           account: Banking.get_account!(scope),
           transaction: transaction
         )}
    end
  end

  # Hiding the button is only a convenience. Banking.refund checks permission.
  @impl true
  def handle_event("refund", _params, socket) do
    case Banking.refund(socket.assigns.current_scope, socket.assigns.transaction.id) do
      {:ok, refund} ->
        {:noreply,
         socket
         |> put_flash(:info, "Refunded #{Money.format(refund.amount)}.")
         |> push_navigate(to: ~p"/transactions/#{refund.id}")}

      {:error, reason} ->
        {:noreply, socket |> put_flash(:error, Banking.error_message(reason)) |> reload()}
    end
  end

  @impl true
  def handle_info({:transaction_posted, _transaction}, socket), do: {:noreply, reload(socket)}

  defp reload(socket) do
    %{current_scope: scope, transaction: transaction} = socket.assigns
    assign(socket, transaction: Banking.get_transaction(scope, transaction.id))
  end

  defp refundable?(transaction, account) do
    transaction.type == :transfer and incoming?(transaction, account) and
      is_nil(transaction.refund)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.link navigate={~p"/transactions"} class="block w-fit text-sm font-medium hover:underline">
        ← All transactions
      </.link>

      <section class="rounded-2xl border border-base-300 bg-base-100 p-6">
        <p class="break-words text-base-content/70">{title(@transaction, @account)}</p>
        <.signed_amount transaction={@transaction} account={@account} class="text-4xl font-bold" />
        <dl class="mt-6 grid gap-4 text-sm sm:grid-cols-2">
          <div>
            <dt class="text-base-content/70">Date</dt>
            <dd class="font-medium">{format_time(@transaction.inserted_at)}</dd>
          </div>
          <div>
            <dt class="text-base-content/70">Transaction</dt>
            <dd class="font-medium">#{@transaction.id}</dd>
          </div>
          <div :if={@transaction.description} class="sm:col-span-2">
            <dt class="text-base-content/70">Note</dt>
            <dd class="break-words font-medium">{@transaction.description}</dd>
          </div>
        </dl>

        <button
          :if={refundable?(@transaction, @account)}
          id="refund"
          phx-click="refund"
          phx-disable-with="Refunding..."
          data-confirm={"Return #{Money.format(@transaction.amount)} to #{owner(@transaction.from_account)}? This can't be undone."}
          class="mt-6 cursor-pointer rounded-xl border border-base-content/30 px-4 py-2 text-sm font-semibold transition-colors hover:bg-base-200"
        >
          Refund this transfer
        </button>
        <p :if={@transaction.refund} id="refunded" class="mt-6 text-sm">
          Refunded in
          <.link
            navigate={~p"/transactions/#{@transaction.refund.id}"}
            class="font-semibold underline"
          >
            transaction #{@transaction.refund.id}
          </.link>
        </p>
      </section>

      <section class="pt-4">
        <h2 class="mb-3 font-semibold">Ledger entries</h2>
        <div class="overflow-x-auto rounded-2xl border border-base-300">
          <table id="entries" class="w-full text-left text-sm">
            <thead class="bg-base-200">
              <tr>
                <th class="px-2 py-3 sm:px-4 font-medium">Account</th>
                <th class="px-2 py-3 sm:px-4 text-right font-medium">Debit</th>
                <th class="px-2 py-3 sm:px-4 text-right font-medium">Credit</th>
                <th class="px-2 py-3 sm:px-4 text-right font-medium">Your balance</th>
              </tr>
            </thead>
            <tbody class="divide-y divide-base-300 tabular-nums">
              <tr :for={entry <- Enum.sort_by(@transaction.entries, & &1.id)}>
                <td class="px-2 py-3 sm:px-4">
                  <span class="block max-w-28 truncate sm:max-w-none">{owner(entry.account)}</span>
                </td>
                <td class="px-2 py-3 sm:px-4 text-right">
                  {if entry.direction == :debit, do: Money.format(entry.amount)}
                </td>
                <td class="px-2 py-3 sm:px-4 text-right">
                  {if entry.direction == :credit, do: Money.format(entry.amount)}
                </td>
                <%!-- The other person's balance is private, so only yours is shown. --%>
                <td class="px-2 py-3 sm:px-4 text-right">
                  {if entry.account_id == @account.id, do: Money.format(entry.balance_after)}
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
