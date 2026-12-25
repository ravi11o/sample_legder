defmodule LedgerWeb.LedgerComponents do
  @moduledoc "UI pieces shared by the ledger pages, styled with Tailwind."
  use LedgerWeb, :html

  alias Ledger.Money

  attr :transactions, :list, required: true
  attr :account, :map, required: true
  attr :empty, :string, default: "No transactions yet."

  def transaction_list(assigns) do
    ~H"""
    <ul
      id="transactions"
      class="divide-y divide-base-300 overflow-hidden rounded-2xl border border-base-300 bg-base-100"
    >
      <li :if={@transactions == []} class="px-5 py-10 text-center text-sm text-base-content/70">
        {@empty}
      </li>
      <li :for={transaction <- @transactions} id={"transaction-#{transaction.id}"}>
        <.link
          navigate={~p"/transactions/#{transaction.id}"}
          class="flex items-center gap-4 px-5 py-4 transition-colors hover:bg-base-200"
        >
          <span class={[
            "grid size-10 shrink-0 place-items-center rounded-full",
            if(incoming?(transaction, @account),
              do: "bg-emerald-500/15 text-emerald-700 dark:text-emerald-400",
              else: "bg-rose-500/15 text-rose-700 dark:text-rose-400"
            )
          ]}>
            <.icon
              name={
                if incoming?(transaction, @account),
                  do: "hero-arrow-down-left",
                  else: "hero-arrow-up-right"
              }
              class="size-5"
            />
          </span>
          <span class="min-w-0 flex-1">
            <span class="block truncate font-medium">{title(transaction, @account)}</span>
            <span class="block truncate text-sm text-base-content/70">
              {format_time(transaction.inserted_at)}
              <span :if={transaction.type != :deposit && transaction.description}>
                · {transaction.description}
              </span>
            </span>
          </span>
          <.signed_amount transaction={transaction} account={@account} />
        </.link>
      </li>
    </ul>
    """
  end

  attr :transaction, :map, required: true
  attr :account, :map, required: true
  attr :class, :string, default: "font-semibold"

  # The + or - sign carries the meaning too, so color is never the only cue.
  def signed_amount(assigns) do
    ~H"""
    <span class={[
      "shrink-0 tabular-nums",
      @class,
      if(incoming?(@transaction, @account),
        do: "text-emerald-700 dark:text-emerald-400",
        else: "text-rose-700 dark:text-rose-400"
      )
    ]}>
      {if incoming?(@transaction, @account), do: "+", else: "−"}{Money.format(@transaction.amount)}
    </span>
    """
  end

  def incoming?(transaction, account), do: transaction.to_account_id == account.id

  def title(%{type: :deposit}, _account), do: "Added money"

  def title(transaction, account) do
    refund = if transaction.type == :refund, do: "Refund "

    if incoming?(transaction, account),
      do: "#{refund || "Received "}from #{owner(transaction.from_account)}",
      else: "#{refund || "Sent "}to #{owner(transaction.to_account)}"
  end

  def owner(%{type: :system, name: name}), do: name
  def owner(%{user: user}), do: user.email

  def format_time(time), do: Calendar.strftime(time, "%d %b %Y, %H:%M UTC")
end
