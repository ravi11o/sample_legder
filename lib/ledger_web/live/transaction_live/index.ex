defmodule LedgerWeb.TransactionLive.Index do
  @moduledoc "Full history. The filter and page live in the URL, so links and Back work."
  use LedgerWeb, :live_view

  import LedgerWeb.LedgerComponents
  alias Ledger.Banking

  @filters [{"all", "All"}, {"in", "Money in"}, {"out", "Money out"}]
  @max_page 10_000

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    if connected?(socket), do: Banking.subscribe(scope)

    {:ok,
     assign(socket,
       page_title: "Transactions",
       account: Banking.get_account!(scope),
       filters: @filters
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    direction = if params["direction"] in ["in", "out"], do: params["direction"], else: "all"
    {:noreply, socket |> assign(direction: direction, page: page(params["page"])) |> load()}
  end

  @impl true
  def handle_info({:transaction_posted, _transaction}, socket), do: {:noreply, load(socket)}

  # URL values are untrusted, so anything odd falls back to page 1.
  defp page(value) do
    case Ecto.Type.cast(:integer, value) do
      {:ok, page} when page in 1..@max_page -> page
      _ -> 1
    end
  end

  defp load(socket) do
    %{current_scope: scope, direction: direction, page: page} = socket.assigns

    {transactions, more?} =
      Banking.list_transactions(scope, direction: String.to_existing_atom(direction), page: page)

    assign(socket, transactions: transactions, more?: more?)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>Transactions</.header>
      <nav class="flex gap-2" aria-label="Filter transactions">
        <.link
          :for={{value, label} <- @filters}
          patch={~p"/transactions?#{%{direction: value}}"}
          aria-current={@direction == value && "page"}
          class={[
            "rounded-full px-4 py-1.5 text-sm font-medium transition-colors",
            if(@direction == value,
              do: "bg-indigo-700 text-white",
              else: "bg-base-200 hover:bg-base-300"
            )
          ]}
        >
          {label}
        </.link>
      </nav>

      <.transaction_list transactions={@transactions} account={@account} />

      <nav
        :if={@page > 1 || @more?}
        class="flex items-center justify-between text-sm"
        aria-label="Pages"
      >
        <span>
          <.link
            :if={@page > 1}
            id="newer"
            patch={~p"/transactions?#{%{direction: @direction, page: @page - 1}}"}
            class="font-medium hover:underline"
          >
            ← Newer
          </.link>
        </span>
        <span class="text-base-content/70">Page {@page}</span>
        <span>
          <.link
            :if={@more?}
            id="older"
            patch={~p"/transactions?#{%{direction: @direction, page: @page + 1}}"}
            class="font-medium hover:underline"
          >
            Older →
          </.link>
        </span>
      </nav>
    </Layouts.app>
    """
  end
end
