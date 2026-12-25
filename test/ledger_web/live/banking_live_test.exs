defmodule LedgerWeb.BankingLiveTest do
  # Not async: deposits lock the one shared system account.
  use LedgerWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Ledger.{AccountsFixtures, BankingFixtures}
  alias Ledger.Banking

  setup :register_and_log_in_user

  setup %{scope: scope} do
    deposit_fixture(scope, "100")
    %{bob: user_scope_fixture()}
  end

  test "every page needs login" do
    for path <- ~w(/dashboard /transfers/new /deposits/new /transactions /transactions/1) do
      assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(build_conn(), path)
    end
  end

  test "home shows a landing page, or the dashboard when logged in", %{conn: conn} do
    {:ok, _lv, html} = live(build_conn(), ~p"/")
    assert html =~ "Create an account"
    assert {:error, {:redirect, %{to: "/dashboard"}}} = live(conn, ~p"/")
  end

  test "dashboard updates live when money arrives", %{conn: conn, scope: scope, bob: bob} do
    {:ok, lv, _html} = live(conn, ~p"/dashboard")
    assert has_element?(lv, "#balance", "₹100.00")

    deposit_fixture(bob, "50")
    {:ok, transaction} = Banking.transfer(bob, transfer_params(scope, "25"))

    assert has_element?(lv, "#balance", "₹125.00")
    assert has_element?(lv, "#transaction-#{transaction.id}", "Received from #{bob.user.email}")
  end

  test "adds money", %{conn: conn, scope: scope} do
    {:ok, lv, _html} = live(conn, ~p"/deposits/new")
    lv |> form("#deposit-form", deposit: %{amount: "1,000.50"}) |> render_submit()
    assert_redirect(lv, ~p"/dashboard")
    assert balance(scope) == 110_050
  end

  test "sends money and shows both entries", %{conn: conn, bob: bob} do
    {:ok, lv, _html} = live(conn, ~p"/transfers/new")

    {:ok, show, html} =
      lv
      |> form("#transfer-form",
        transfer: %{recipient_email: bob.user.email, amount: "40", description: "Lunch"}
      )
      |> render_submit()
      |> follow_redirect(conn)

    assert html =~ "Lunch"
    assert has_element?(show, "#entries", "₹40.00")
    assert has_element?(show, "#entries", "₹60.00")
    refute has_element?(show, "#refund")
    assert balance(bob) == 4_000
  end

  test "submitting the same form twice charges once", %{conn: conn, scope: scope, bob: bob} do
    {:ok, lv, _html} = live(conn, ~p"/transfers/new")
    form = form(lv, "#transfer-form", transfer: %{recipient_email: bob.user.email, amount: "10"})
    [key] = Regex.run(~r/value="([0-9a-f-]{36})"/, render(form), capture: :all_but_first)
    render_submit(form)

    {:ok, retry, _html} = live(conn, ~p"/transfers/new")

    render_submit(retry, "save", %{
      "transfer" => transfer_params(bob, "10", %{"idempotency_key" => key, "description" => ""})
    })

    assert balance(scope) == 9_000
  end

  test "shows errors while typing and on submit", %{conn: conn, bob: bob} do
    {:ok, lv, _html} = live(conn, ~p"/transfers/new")

    assert lv |> form("#transfer-form", transfer: %{amount: "1.234"}) |> render_change() =~
             "must be a number like 120.50"

    assert lv
           |> form("#transfer-form", transfer: %{recipient_email: bob.user.email, amount: "500"})
           |> render_submit() =~ "is more than your balance"

    assert balance(bob) == 0
  end

  test "history filters and pages", %{conn: conn, scope: scope, bob: bob} do
    for _ <- 1..21, do: {:ok, _} = Banking.transfer(scope, transfer_params(bob, "1"))

    {:ok, lv, _html} = live(conn, ~p"/transactions?direction=out")
    refute has_element?(lv, "#transactions", "Added money")
    lv |> element("#older") |> render_click()
    assert_patch(lv, ~p"/transactions?direction=out&page=2")
    refute has_element?(lv, "#older")

    {:ok, lv, _html} = live(conn, ~p"/transactions?direction=junk&page=-4")
    assert has_element?(lv, "nav", "Page 1")
  end

  test "the recipient can refund", %{conn: conn, scope: scope, bob: bob} do
    {:ok, transfer} = Banking.transfer(scope, transfer_params(bob, "40"))
    bob_conn = log_in_user(build_conn(), bob.user)

    {:ok, lv, html} = live(bob_conn, ~p"/transactions/#{transfer.id}")
    # Alice's balance (₹60) must not leak to Bob.
    refute html =~ "₹60.00"
    lv |> element("#refund") |> render_click()

    assert balance(scope) == 10_000
    {:ok, lv, _html} = live(conn, ~p"/transactions/#{transfer.id}")
    assert has_element?(lv, "#refunded")
  end

  test "the sender can't refund, even with a forged event", %{conn: conn, scope: s, bob: bob} do
    {:ok, transfer} = Banking.transfer(s, transfer_params(bob, "40"))
    {:ok, lv, _html} = live(conn, ~p"/transactions/#{transfer.id}")
    assert render_click(lv, "refund", %{}) =~ "only refund transfers you received"
    assert balance(s) == 6_000
  end

  test "other people's transactions are hidden", %{conn: conn, bob: bob} do
    other = deposit_fixture(bob, "5")

    for id <- [other.id, "abc"] do
      assert {:error, {:live_redirect, %{to: "/transactions"}}} =
               live(conn, "/transactions/#{id}")
    end
  end
end
