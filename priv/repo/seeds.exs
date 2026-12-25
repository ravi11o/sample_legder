# Demo users for local development. Run with: mix run priv/repo/seeds.exs
# Safe to run more than once: existing users are left alone.
alias Ledger.{Accounts, Banking, Repo}
alias Ledger.Accounts.{Scope, User}

# Known passwords must never reach a deployed database.
if Application.get_env(:ledger, :dev_routes) do
  for email <- ["alice@example.com", "bob@example.com"], !Accounts.get_user_by_email(email) do
    {:ok, user} = Accounts.register_user(%{email: email})
    {:ok, {user, _}} = Accounts.update_user_password(user, %{password: "ledger-demo-123"})
    user = user |> User.confirm_changeset() |> Repo.update!()

    {:ok, _} =
      Banking.deposit(Scope.for_user(user), %{
        "amount" => "1000",
        "idempotency_key" => Ecto.UUID.generate()
      })

    IO.puts("Created #{email} with ₹1,000.00")
  end
end
