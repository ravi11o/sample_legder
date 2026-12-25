defmodule LedgerWeb.DepositLive do
  @moduledoc "The Add money form. The money is simulated."
  use LedgerWeb, :live_view

  alias Ledger.{Banking, Money}
  alias Ledger.Banking.DepositRequest

  @impl true
  def mount(_params, _session, socket) do
    form = to_form(%{"idempotency_key" => Ecto.UUID.generate()}, as: "deposit")
    {:ok, assign(socket, page_title: "Add money", form: form)}
  end

  @impl true
  def handle_event("validate", %{"deposit" => params}, socket) do
    changeset = params |> DepositRequest.changeset() |> Map.put(:action, :validate)
    {:noreply, assign(socket, form: to_form(changeset, as: "deposit"))}
  end

  def handle_event("save", %{"deposit" => params}, socket) do
    case Banking.deposit(socket.assigns.current_scope, params) do
      {:ok, transaction} ->
        {:noreply,
         socket
         |> put_flash(:info, "Added #{Money.format(transaction.amount)}.")
         |> push_navigate(to: ~p"/dashboard")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "deposit"))}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, Banking.error_message(reason))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <div class="mx-auto max-w-md">
        <.header>
          Add money
          <:subtitle>This is test money. No real payment is made.</:subtitle>
        </.header>
        <.form for={@form} id="deposit-form" phx-change="validate" phx-submit="save">
          <.input field={@form[:idempotency_key]} type="hidden" />
          <.input
            field={@form[:amount]}
            label="Amount (₹)"
            inputmode="decimal"
            placeholder="0.00"
            phx-debounce="300"
            autocomplete="off"
            required
          />
          <.button variant="primary" class="btn btn-primary mt-2 w-full" phx-disable-with="Adding...">
            Add money
          </.button>
        </.form>
      </div>
    </Layouts.app>
    """
  end
end
