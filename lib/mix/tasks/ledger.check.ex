defmodule Mix.Tasks.Ledger.Check do
  @shortdoc "Checks that every transaction balances and stored balances are right"
  @moduledoc "#{@shortdoc}. Exits with an error if a problem is found."
  use Mix.Task

  alias Ledger.Banking.Reconciliation

  @requirements ["app.start"]

  @impl true
  def run(_args) do
    result = Reconciliation.run()

    if Reconciliation.ok?(result) do
      Mix.shell().info("Ledger OK: all transactions balance and all balances match.")
    else
      Mix.raise("Ledger check failed: #{inspect(result, charlists: :as_lists)}")
    end
  end
end
