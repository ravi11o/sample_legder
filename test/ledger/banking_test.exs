defmodule Ledger.BankingTest do
  # Not async: deposits lock the one shared system account.
  use Ledger.DataCase, async: false

  import Ledger.{AccountsFixtures, BankingFixtures}

  alias Ledger.Accounts
  alias Ledger.Banking
  alias Ledger.Banking.{Account, Entry, Reconciliation, Transaction}

  setup do
    alice = user_scope_fixture()
    bob = user_scope_fixture()
    deposit_fixture(alice, "100")
    %{alice: alice, bob: bob}
  end

  defp counts, do: {Repo.aggregate(Transaction, :count), Repo.aggregate(Entry, :count)}

  test "sign-up opens an empty account; a failed sign-up leaves none" do
    before = Repo.aggregate(Account, :count)
    {:ok, user} = Accounts.register_user(%{email: "new@example.com"})
    assert %{balance: 0, type: :user} = Repo.get_by!(Account, user_id: user.id)
    assert {:error, _} = Accounts.register_user(%{email: "new@example.com"})
    assert Repo.aggregate(Account, :count) == before + 1
  end

  test "a transfer moves money and writes a matching debit and credit", %{alice: alice, bob: bob} do
    {:ok, transaction} = Banking.transfer(alice, transfer_params(bob, "30.25"))

    assert balance(alice) == 6975
    assert balance(bob) == 3025

    entries =
      Repo.all(from e in Entry, where: e.transaction_id == ^transaction.id, order_by: e.id)

    assert [%{direction: :debit, balance_after: 6975}, %{direction: :credit, balance_after: 3025}] =
             entries

    assert Reconciliation.ok?(Reconciliation.run())
  end

  describe "rollback" do
    # A temporary trigger makes Postgres itself fail on the second entry, when
    # the transaction, first entry and sender's balance are already written.
    test "a failure halfway leaves no trace", %{alice: alice, bob: bob} do
      Repo.query!("""
      CREATE FUNCTION fail_credit() RETURNS trigger AS $$
      BEGIN RAISE EXCEPTION 'simulated crash'; END; $$ LANGUAGE plpgsql
      """)

      Repo.query!("""
      CREATE TRIGGER fail_credit BEFORE INSERT ON entries FOR EACH ROW
      WHEN (NEW.direction = 'credit') EXECUTE FUNCTION fail_credit()
      """)

      before = counts()

      assert_raise Postgrex.Error, ~r/simulated crash/, fn ->
        Banking.transfer(alice, transfer_params(bob, "10"))
      end

      assert counts() == before
      assert balance(alice) == 10_000
      assert balance(bob) == 0
    end

    test "insufficient funds changes nothing", %{alice: alice, bob: bob} do
      before = counts()
      assert {:error, changeset} = Banking.transfer(alice, transfer_params(bob, "100.01"))
      assert %{amount: ["is more than your balance"]} = errors_on(changeset)
      assert counts() == before
      assert balance(alice) == 10_000
    end
  end

  describe "idempotency" do
    test "submitting twice charges once", %{alice: alice, bob: bob} do
      params = transfer_params(bob, "10")
      {:ok, first} = Banking.transfer(alice, params)
      {:ok, second} = Banking.transfer(alice, params)
      assert first.id == second.id
      assert balance(alice) == 9_000
    end

    test "reusing a key with other details is rejected", %{alice: alice, bob: bob} do
      params = transfer_params(bob, "10")
      {:ok, _} = Banking.transfer(alice, params)

      assert {:error, :idempotency_conflict} =
               Banking.transfer(alice, %{params | "amount" => "20"})

      assert balance(alice) == 9_000
    end
  end

  test "rejects bad transfers with a message on the right field", %{alice: alice, bob: bob} do
    for {params, field} <- [
          {transfer_params(alice, "1"), :recipient_email},
          {%{transfer_params(bob, "1") | "recipient_email" => "no@example.com"},
           :recipient_email},
          {transfer_params(bob, "0"), :amount},
          {transfer_params(bob, "-1"), :amount},
          {transfer_params(bob, "10000000.01"), :amount},
          {%{transfer_params(bob, "1") | "idempotency_key" => "junk"}, :idempotency_key}
        ] do
      assert {:error, changeset} = Banking.transfer(alice, params)
      assert Map.has_key?(errors_on(changeset), field)
    end

    assert balance(alice) == 10_000
  end

  describe "refunds" do
    setup %{alice: alice, bob: bob} do
      {:ok, transfer} = Banking.transfer(alice, transfer_params(bob, "40"))
      %{transfer: transfer}
    end

    test "the recipient can refund once", %{alice: alice, bob: bob, transfer: transfer} do
      assert {:ok, %{type: :refund} = refund} = Banking.refund(bob, transfer.id)
      assert balance(alice) == 10_000
      assert balance(bob) == 0

      deposit_fixture(bob, "100")
      assert {:error, :already_refunded} = Banking.refund(bob, transfer.id)
      assert {:error, :not_refundable} = Banking.refund(alice, refund.id)
      assert Reconciliation.ok?(Reconciliation.run())
    end

    test "senders and strangers cannot refund", %{alice: alice, transfer: transfer} do
      assert {:error, :not_refundable} = Banking.refund(alice, transfer.id)
      assert {:error, :not_found} = Banking.refund(user_scope_fixture(), transfer.id)
    end

    test "fails if the money was already spent", %{alice: alice, bob: bob, transfer: transfer} do
      {:ok, _} = Banking.transfer(bob, transfer_params(alice, "1"))
      assert {:error, :insufficient_funds} = Banking.refund(bob, transfer.id)
      assert balance(bob) == 3_900
    end
  end

  test "history is private, filtered and paged", %{alice: alice, bob: bob} do
    {:ok, transfer} = Banking.transfer(alice, transfer_params(bob, "1"))

    assert {[%{type: :transfer}, %{type: :deposit}], false} = Banking.list_transactions(alice)
    assert {[%{type: :transfer}], true} = Banking.list_transactions(alice, page_size: 1)
    assert {[%{type: :deposit}], false} = Banking.list_transactions(alice, page_size: 1, page: 2)
    assert {[%{type: :deposit}], false} = Banking.list_transactions(alice, direction: :in)
    assert {[%{type: :transfer}], false} = Banking.list_transactions(alice, direction: :out)

    assert Banking.get_transaction(bob, transfer.id)
    refute Banking.get_transaction(user_scope_fixture(), transfer.id)
    for id <- ["abc", "0", "99999999999999999999"], do: refute(Banking.get_transaction(bob, id))
  end

  describe "database safeguards" do
    # Each failed statement aborts the sandbox transaction, hence one per test.
    test "transactions cannot be edited" do
      assert_raise Postgrex.Error, ~r/immutable/, fn ->
        Repo.update_all(Transaction, set: [amount: 1])
      end
    end

    test "entries cannot be deleted" do
      assert_raise Postgrex.Error, ~r/immutable/, fn -> Repo.delete_all(Entry) end
    end

    test "a user balance cannot go negative", %{alice: alice} do
      assert_raise Postgrex.Error, ~r/balance_must_not_be_negative/, fn ->
        Repo.update_all(from(a in Account, where: a.user_id == ^alice.user.id),
          set: [balance: -1]
        )
      end
    end
  end

  test "reconciliation detects a tampered balance", %{alice: alice} do
    account = Banking.get_account!(alice)
    Repo.update_all(from(a in Account, where: a.id == ^account.id), inc: [balance: 1])
    assert Reconciliation.run().mismatched_accounts == [account.id]
  end
end
