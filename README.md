# Ledger

A small double-entry ledger built with Elixir, Phoenix LiveView, Tailwind CSS and
Postgres. Users sign up, add test money, send it to each other, and refund
transfers they received.

## Run it

You need Elixir, and Postgres on port 5432 with a `postgres` / `postgres` login
(change this in `config/dev.exs`).

```sh
mix setup        # dependencies, database, demo users, assets
mix phx.server   # then open http://localhost:4000
mix test         # all tests
mix ledger.check # audit the whole ledger
```

Demo users, each starting with ₹1,000: `alice@example.com` and `bob@example.com`,
password `ledger-demo-123`. To see live updates, log in as one in a normal window
and the other in a private window.

New sign-ups confirm by email. In development, emails land at
<http://localhost:4000/dev/mailbox>.

---

# How it was built, step by step

## Step 1: Generate the app

```sh
mix phx.new ledger
mix phx.gen.auth Accounts User users --live
```

The first command creates the Phoenix project. The second adds sign-up, login and
sessions. After login, every page has a `current_scope` holding the user. The
paying account is always looked up from that scope, never from the form, so nobody
can spend from another person's account by editing a request.

`UserSessionController` is the one controller left. A LiveView talks over a
WebSocket, which cannot set a cookie, so login needs a normal HTTP request.

## Step 2: Design the tables

Files: `priv/repo/migrations/`

| Table | One row is |
| --- | --- |
| `accounts` | someone's balance |
| `transactions` | one movement of money, from one account to another |
| `entries` | one side of that movement |

**Double entry.** Every transaction has two entries for the same amount: a debit
that lowers one balance and a credit that raises the other. Money is only ever
moved, never created. If Alice sends Bob ₹40:

| Account | Debit | Credit | Balance after |
| --- | --- | --- | --- |
| Alice | ₹40 | | ₹960 |
| Bob | | ₹40 | ₹1,040 |

**Where deposits come from.** A single system account, "External funds", stands
for the outside world. A deposit debits it, so its balance is negative, and all
balances in the ledger always add up to zero.

**Whole paise.** ₹120.50 is stored as the integer `12050`. Floats cannot represent
many decimals exactly, so they slowly lose money. See `lib/ledger/money.ex`.

**Rules in the database itself.** These hold even if the Elixir code has a bug:

- a user's balance cannot go below zero
- an amount must be positive, and the two accounts must differ
- a transfer can be refunded only once
- transactions and entries cannot be updated or deleted (a trigger rejects it)

## Step 3: Move money safely

File: `lib/ledger/banking/posting.ex`. This is the heart of the project. Deposits,
transfers and refunds all go through its `post/1` function.

### Rollback: all or nothing

A transfer writes one transaction, two entries and two balances. If the app stopped
halfway, money could vanish. So everything runs inside `Repo.transact`:

- the function returns `{:ok, _}`: Postgres commits all the changes together
- it returns `{:error, _}`, or anything raises: Postgres undoes all of them

### Locking: one at a time per account

Without a lock, two transfers at the same moment can both spend the same money:

```
Transfer 1: reads ₹100
Transfer 2: reads ₹100
Transfer 1: spends ₹100, saves ₹0
Transfer 2: spends ₹100, saves ₹0    <- ₹200 spent from ₹100
```

`SELECT ... FOR UPDATE` locks both account rows. Transfer 2 now waits at its read
until transfer 1 commits, then reads ₹0 and is refused. Transfers between other
people are not held up.

### Avoiding deadlock

If A→B locks A first while B→A locks B first, each waits for the other forever.
Accounts are therefore always locked in ascending ID order, so both transfers
start with the same row and one simply waits.

If a lock is not free within 5 seconds (`:lock_timeout_ms` in `config/config.exs`),
the transfer stops with "please try again" and nothing is saved.

### Double submits

Each form carries a hidden random ID, the *idempotency key*. If the connection
drops and the form is sent again, the server finds the key and returns the original
transaction instead of paying twice. Reusing a key with different details is
rejected.

### The order matters

1. Set the lock timeout.
2. Lock both accounts.
3. Look for the idempotency key.
4. For a refund, check it was not already refunded.
5. Check the balance.
6. Insert the transaction and both entries, and update both balances.

Steps 3 to 5 come *after* locking. Checked earlier, their answers could be out of
date by the time the money moves.

## Step 4: Add the public API

File: `lib/ledger/banking.ex`

The pages call this module and never touch the database. It validates input,
finds the recipient, calls `Posting`, and turns errors into messages next to the
right form field.

- **Only the recipient can refund.** If senders could, they could take back any
  payment. Refunds are new transactions; the original is never changed.
- **Notifications go out after the commit**, so nobody is told about money that
  was rolled back.

## Step 5: Build the pages

Files: `lib/ledger_web/live/`, shared pieces in
`lib/ledger_web/components/ledger_components.ex`

| Page | Module |
| --- | --- |
| `/` | `HomeLive` |
| `/dashboard` | `DashboardLive` |
| `/transfers/new` | `TransferLive` |
| `/deposits/new` | `DepositLive` |
| `/transactions` | `TransactionLive.Index` |
| `/transactions/:id` | `TransactionLive.Show` |

A LiveView is a server process that holds a page's state:

- `mount` loads the starting data
- `handle_event` reacts to the browser, such as typing or submitting
- `handle_info` reacts to messages from the server, such as money arriving
- `render` describes the HTML; LiveView sends only what changed

**Live balance.** Pages subscribe to their user's channel through Phoenix PubSub.
When a transfer commits, both users' pages get a message and reload their data from
the database.

**Access.** The banking pages sit in the router's `:require_authenticated_user`
session. Each transaction is also checked against the user, and the other person's
balance is never shown.

## Step 6: Test what could go wrong

| File | Proves |
| --- | --- |
| `test/ledger/banking_test.exs` | rollback, double submits, refunds, privacy, database rules |
| `test/ledger/banking/concurrency_test.exs` | locking and deadlock safety |
| `test/ledger_web/live/banking_live_test.exs` | every page |

- **Rollback** is tested by making Postgres fail on the second entry, when half the
  work is already written, and checking that nothing remains.
- **Locking** is tested with 50 simultaneous ₹10 transfers from an account holding
  ₹100. Exactly 10 succeed. These tests use separate database connections, because
  Phoenix's usual test sandbox shares one, which would hide locking bugs. To see
  why the lock matters, remove `lock: "FOR UPDATE"` from `posting.ex` and run them.

## Step 7: Audit

`mix ledger.check` recalculates everything from the entries. It confirms that each
transaction has a matching debit and credit, and that each stored balance equals
the sum of its entries. It exits with an error if not, so it can run on a schedule.

## Limits

INR only, simulated deposits, full refunds only. Failed attempts are shown to the
user but not saved in history.
