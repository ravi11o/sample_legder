defmodule LedgerWeb.TransferLive do
  @moduledoc "The Send money form."
  use LedgerWeb, :live_view

  alias Ledger.{Banking, Money}
  alias Ledger.Banking.TransferRequest

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    if connected?(socket), do: Banking.subscribe(scope)

    # One key per form. It sits in a hidden field, so if the connection drops
    # and the form is sent again, the server recognises the same request.
    form = to_form(%{"idempotency_key" => Ecto.UUID.generate()}, as: "transfer")

    {:ok,
     assign(socket,
       page_title: "Send money",
       form: form,
       balance: Banking.get_account!(scope).balance
     )}
  end

  @impl true
  def handle_event("validate", %{"transfer" => params}, socket) do
    changeset = params |> TransferRequest.changeset() |> Map.put(:action, :validate)
    {:noreply, assign(socket, form: to_form(changeset, as: "transfer"))}
  end

  def handle_event("save", %{"transfer" => params}, socket) do
    case Banking.transfer(socket.assigns.current_scope, params) do
      {:ok, transaction} ->
        {:noreply,
         socket
         |> put_flash(:info, "Sent #{Money.format(transaction.amount)}.")
         |> push_navigate(to: ~p"/transactions/#{transaction.id}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "transfer"))}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, Banking.error_message(reason))}
    end
  end

  @impl true
  def handle_info({:transaction_posted, _transaction}, socket) do
    balance = Banking.get_account!(socket.assigns.current_scope).balance
    {:noreply, assign(socket, balance: balance)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-md">
        <.header>
          Send money
          <:subtitle>Available: {Money.format(@balance)}</:subtitle>
        </.header>
        <.form for={@form} id="transfer-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:idempotency_key]} type="hidden" />
          <.input
            field={@form[:recipient_email]}
            type="email"
            label="Recipient's email"
            phx-debounce="blur"
            autocomplete="off"
            required
          />
          <.input
            field={@form[:amount]}
            label="Amount (₹)"
            inputmode="decimal"
            placeholder="0.00"
            phx-debounce="300"
            autocomplete="off"
            required
          />
          <.input
            field={@form[:description]}
            label="Note (optional)"
            maxlength="140"
            phx-debounce="300"
          />
          <.button variant="primary" class="btn btn-primary mt-2 w-full" phx-disable-with="Sending...">
            Send money
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end
end
