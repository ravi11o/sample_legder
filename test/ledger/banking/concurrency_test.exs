defmodule Ledger.Banking.ConcurrencyTest do
  @moduledoc """
  Tests locking with real, separate database connections.

  The usual sandbox puts every process on one shared connection, where row locks
  never conflict and locking bugs stay hidden. `unboxed_run/2` avoids that, but
  commits for real, so this test cleans up after itself.
  """
  use ExUnit.Case, async: false

  import Ecto.Query
  import Ledger.{AccountsFixtures, BankingFixtures}

  alias Ecto.Adapters.SQL.Sandbox
  alias Ledger.Accounts.User
  alias Ledger.{Banking, Repo}
  alias Ledger.Banking.{Account, Reconciliation}

  setup do
    clean = fn -> Sandbox.unboxed_run(Repo, &clean_database/0) end
    clean.()
    on_exit(clean)

    Sandbox.unboxed_run(Repo, fn ->
      alice = user_scope_fixture()
      bob = user_scope_fixture()
      deposit_fixture(alice, "100")
      deposit_fixture(bob, "100")
      %{alice: alice, bob: bob}
    end)
  end

  # TRUNCATE skips the row triggers that make these tables immutable.
  defp clean_database do
    Repo.query!("TRUNCATE entries, transactions")
    Repo.delete_all(from a in Account, where: a.type == :user)
    Repo.update_all(Account, set: [balance: 0])
    Repo.delete_all(User)
  end

  # Runs every function at once, each on its own connection.
  defp run_together(funs) do
    funs
    |> Enum.map(fn fun -> Task.async(fn -> Sandbox.unboxed_run(Repo, fun) end) end)
    |> Task.await_many(30_000)
  end

  defp read(fun), do: Sandbox.unboxed_run(Repo, fun)

  test "50 parallel transfers never overspend", %{alice: alice, bob: bob} do
    # ₹100 covers exactly 10 transfers of ₹10.
    results =
      run_together(
        for _ <- 1..50, do: fn -> Banking.transfer(alice, transfer_params(bob, "10")) end
      )

    assert Enum.count(results, &match?({:ok, _}, &1)) == 10
    assert Enum.count(results, &match?({:error, %Ecto.Changeset{}}, &1)) == 40
    assert read(fn -> {balance(alice), balance(bob)} end) == {0, 20_000}
    assert read(fn -> Reconciliation.ok?(Reconciliation.run()) end)
  end

  test "opposite transfers do not deadlock", %{alice: alice, bob: bob} do
    results =
      run_together(
        for _ <- 1..20, {from, to} <- [{alice, bob}, {bob, alice}] do
          fn -> Banking.transfer(from, transfer_params(to, "1")) end
        end
      )

    assert Enum.all?(results, &match?({:ok, _}, &1))
    assert read(fn -> {balance(alice), balance(bob)} end) == {10_000, 10_000}
    assert read(fn -> Reconciliation.ok?(Reconciliation.run()) end)
  end

  test "the same request sent 10 times at once charges once", %{alice: alice, bob: bob} do
    params = transfer_params(bob, "10")
    results = run_together(for _ <- 1..10, do: fn -> Banking.transfer(alice, params) end)

    assert [_one_id] = results |> Enum.map(fn {:ok, t} -> t.id end) |> Enum.uniq()
    assert read(fn -> balance(alice) end) == 9_000
  end

  test "parallel refunds pay back once", %{alice: alice, bob: bob} do
    {:ok, transfer} = read(fn -> Banking.transfer(alice, transfer_params(bob, "10")) end)
    results = run_together(for _ <- 1..5, do: fn -> Banking.refund(bob, transfer.id) end)

    assert Enum.count(results, &match?({:ok, _}, &1)) == 1
    assert Enum.count(results, &(&1 == {:error, :already_refunded})) == 4
    assert read(fn -> balance(alice) end) == 10_000
  end

  test "gives up cleanly when an account stays locked", %{alice: alice, bob: bob} do
    test_pid = self()

    holder =
      Task.async(fn ->
        Sandbox.unboxed_run(Repo, fn ->
          Repo.transact(fn ->
            Repo.one!(from a in Account, where: a.user_id == ^alice.user.id, lock: "FOR UPDATE")
            send(test_pid, :locked)

            receive do
              :release -> {:ok, nil}
            end
          end)
        end)
      end)

    assert_receive :locked, 5_000

    assert {:error, :busy} =
             read(fn -> Banking.transfer(alice, transfer_params(bob, "10")) end)

    send(holder.pid, :release)
    Task.await(holder)
    assert read(fn -> balance(alice) end) == 10_000
  end
end
