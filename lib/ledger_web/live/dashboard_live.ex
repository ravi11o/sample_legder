defmodule LedgerWeb.DashboardLive do
  @moduledoc "Balance and recent activity, updated live when money moves."
  use LedgerWeb, :live_view

  import LedgerWeb.LedgerComponents
  alias Ledger.{Banking, Money}

  @impl true
  def mount(_params, _session, socket) do
    # mount runs twice: once for the HTML page, once for the live connection.
    # Only the second stays open to receive messages.
    if connected?(socket), do: Banking.subscribe(socket.assigns.current_scope)
    {:ok, socket |> assign(page_title: "Dashboard") |> load()}
  end

  @impl true
  def handle_info({:transaction_posted, _transaction}, socket), do: {:noreply, load(socket)}

  # Reads from the database instead of adjusting the shown balance, so a missed
  # or repeated message can never leave a wrong number on screen.
  defp load(socket) do
    scope = socket.assigns.current_scope
    {transactions, _more?} = Banking.list_transactions(scope, page_size: 10)
    assign(socket, account: Banking.get_account!(scope), transactions: transactions)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="rounded-3xl bg-indigo-700 p-6 text-white shadow-lg sm:p-8">
        <p class="text-sm text-indigo-100">Available balance</p>
        <p id="balance" class="mt-1 text-4xl font-bold tracking-tight tabular-nums sm:text-5xl">
          {Money.format(@account.balance)}
        </p>
        <div class="mt-6 flex flex-wrap gap-3">
          <.link
            navigate={~p"/transfers/new"}
            class="inline-flex items-center gap-2 rounded-xl bg-white px-4 py-2.5 font-semibold text-indigo-700 transition hover:bg-indigo-50"
          >
            <.icon name="hero-paper-airplane" class="size-5" /> Send money
          </.link>
          <.link
            navigate={~p"/deposits/new"}
            class="inline-flex items-center gap-2 rounded-xl border border-white/40 px-4 py-2.5 font-semibold transition hover:bg-white/10"
          >
            <.icon name="hero-plus" class="size-5" /> Add money
          </.link>
        </div>
      </section>

      <section class="pt-4">
        <div class="mb-3 flex items-center justify-between">
          <h2 class="font-semibold">Recent activity</h2>
          <.link navigate={~p"/transactions"} class="text-sm font-medium hover:underline">
            View all
          </.link>
        </div>
        <.transaction_list
          transactions={@transactions}
          account={@account}
          empty="Nothing here yet. Add money to get started."
        />
      </section>
    </Layouts.app>
    """
  end
end
