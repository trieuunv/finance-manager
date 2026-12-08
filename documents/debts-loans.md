# Debts, loans and partial repayments

Open **Home → Debts and loans** or **Options → Debts and loans**. Create a
borrowed or lent balance with a person, principal, currency, optional due date,
and optional reference interest rate. Each direction/status can be filtered.
Outstanding totals are shown separately for each currency.

Choose **Track an existing balance only** when the money was already received or
lent; creating that record does not change a wallet. Alternatively, select an
initial wallet: borrowing credits it and lending debits it. Wallet and debt must
belong to the same user and use the same currency.

Details show principal, paid/remaining amounts, progress, due date/overdue state,
and all repayments, newest first. Record any positive partial amount up to the
remaining balance, choose a wallet, and optionally enter a payment date and note.
**Fill remaining amount** fills the amount needed to settle the balance. Borrowed
repayments debit the wallet; repayments received on loans credit it. Reaching zero
automatically marks the record fully paid. Insufficient funds, overpayments and
currency mismatches are rejected without changing balances or history.

The UI supports English/Vietnamese, localized amount/date input, dark mode,
narrow screens, refresh/retry states and shared amount privacy. Hiding amounts
also hides payment progress and the reference interest rate. Debt notifications
open the current detail screen, where repayments can be recorded.

## Accounting and history

- Each wallet movement and corresponding debt/payment write commits in one
  database transaction. A locked debt row serializes repayments, edits and deletes;
  conditional wallet writes prevent competing repayments from overspending.
- Creation and payment requests require UUID v4 request IDs. A retry with the same
  payload returns the existing result without moving money again. Reusing an ID
  for another payload returns 409. Creation retries remain valid after metadata
  edits; payment retries remain valid after settlement.
- Principal, currency and borrowed/lent direction are immutable after creation.
  Edit the person's name, reference interest and due date; null clears the date.
  Interest is metadata only: no automatic accrual, interest schedule or interest
  payment allocation is implemented. Payments reduce principal only.
- Marking a balance **Unresolved** does not forgive it, remove it from net worth,
  or prevent later repayments. **Resume tracking** returns it to active status.
  Fully paid status requires a zero remaining balance; it cannot bypass payment.
- New wallet movements do not create income/expense transactions, and principal
  repayments do not affect spending budgets or income/expense reports. This
  records personal bookkeeping and does not initiate a bank transfer.
- Net worth includes outstanding lent principal as an asset and borrowed principal
  as a liability, including unresolved balances. Wallets, savings and debts are
  read from one database snapshot. Conversion uses existing exchange-rate rules;
  missing rates leave net worth incomplete. Movements involving a wallet included
  in totals preserve net worth. Wallet exclusion applies to the wallet balance;
  outstanding debt itself is always counted.
- Only a newly created tracking-only record with no payments and unchanged
  principal can be deleted. Disbursed records, legacy records and repayment history
  are retained. Wallets referenced by origination or repayments cannot be deleted
  or have their currency changed.

The app retains unconfirmed creation/payment payloads and request IDs in memory
for the signed-in session. Closing and reopening the form restores the frozen
payload for a safe retry. A confirmed business rejection permits correction.
Pending requests are cleared on account/session changes. After restarting the app
or signing out, inspect the refreshed list/history before starting another request.
These operations require a connection and are not queued as offline transactions.

## API

All routes under `/api/v1/debts-loans` require JWT authentication. Reads and writes
are scoped to the owner; another user's resources return 404.

| Method/path | Input/result |
| --- | --- |
| `GET /` | Optional `type` and `status`; data includes payment count/progress, summary groups remaining balances by currency |
| `POST /` | `personName`, `type` (`BORROWED`/`LENT`), positive `totalAmount`, UUID `requestId`; optional `currency`, `walletId`, ISO `dueDate`, `interestRate` |
| `GET /:id` | Full details, initial-wallet ID/name when known, complete payment history with wallet ID/name, `openingPaidAmount` for legacy amounts preceding history |
| `PUT /:id` | Optional `personName`, `dueDate` (null clears), `interestRate`, `status` (`ACTIVE`/`DEFAULTED`/`FULLY_PAID`) |
| `DELETE /:id` | Delete an eligible untouched tracking-only record |
| `POST /:id/payments` | `walletId`, positive `amount`, UUID `requestId`; optional ISO `paymentDate` and `note` |
| `GET /:id/payments` | All payments ordered by date then ID descending, with wallet ID/name |

Amounts are at most 999999999999 and use exact database decimals. VND/JPY accept
whole amounts; USD/EUR/GBP/SGD/AUD/CAD accept two decimal places. Names are trimmed,
nonempty and limited to 100 characters; payment notes are limited to 500. Currency
defaults to the account base currency. Interest is between 0 and 999.99 percent.

## Migration and validation

In `backend`, apply migration `20261208010000_debts_loans` with
`npx prisma migrate deploy`, then run `npx prisma generate` before serving this code.
The migration adds currency, creation metadata, request IDs, an optional initial
wallet relation and a history index. Existing debt/payment amounts and dates are
preserved, currency defaults to VND (the original API's denomination), and legacy
request IDs remain null. Legacy initial-wallet movements cannot be reliably
reconstructed, so these records cannot be deleted through the debt API. Existing
income/expense transactions created by the previous API remain unchanged.

Backups include the new fields through the existing export/import format. Restore
validates initial-wallet ownership alongside repayment-wallet ownership.

Run `npm run build`, `npm test -- --runInBand`, and
`npm run test:debts:integration`. The integration fixture uses local PostgreSQL
configured by `DEBTS_TEST_DATABASE_URL` or `DATABASE_URL`, creates a uniquely named
temporary database, builds the old schema, seeds a legacy debt/payment and applies
the actual migration. It checks validation, ownership, full history, partial/full
repayments, insufficient funds, currency matching, exact cents, concurrent requests,
idempotent retries, preservation of net worth and history guards. Only the fixture
database is dropped; the application database is untouched.

In `frontend_app`, run `flutter analyze` and `flutter test`. The debt widget tests
cover creation, filters, full history, amount privacy, repayment validation,
receiving into an empty wallet, date clearing, retry/error states and session reset.
