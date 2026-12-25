defmodule LedgerWeb.HomeLive do
  @moduledoc "Public landing page. Signed-in users go straight to their dashboard."
  use LedgerWeb, :live_view

  @impl true
  def mount(_params, _session, %{assigns: %{current_scope: %{user: _}}} = socket),
    do: {:ok, redirect(socket, to: ~p"/dashboard")}

  def mount(_params, _session, socket), do: {:ok, assign(socket, page_title: "Welcome")}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <section class="py-12 text-center">
        <h1 class="text-4xl font-bold tracking-tight sm:text-5xl">Send money. Keep the receipts.</h1>
        <p class="mx-auto mt-4 max-w-lg text-base-content/70">
          A practice ledger where every transfer completes fully or not at all.
        </p>
        <div class="mt-8 flex justify-center gap-3">
          <.button navigate={~p"/users/register"} variant="primary">Create an account</.button>
          <.button navigate={~p"/users/log-in"}>Log in</.button>
        </div>
      </section>
    </Layouts.app>
    """
  end
end
