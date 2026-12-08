# Savings goals and contribution history

Open **Home → Savings goals** or **Options → Savings goals**. Create a named goal,
choose its currency, target amount and optional target date, and optionally record
savings already set aside. Opening savings do not debit a wallet and must represent
money outside existing wallet balances to avoid counting it twice.

The list filters in-progress, achieved and cancelled goals. Details show the saved
and remaining amounts, progress, target date, opening savings and the full
contribution history, newest first. Each contribution retains its amount, source
wallet, timestamp and optional note. English/Vietnamese, localized amount/date
entry, dark mode, narrow screens, retry states and amount privacy are supported.
Hidden amounts also hide the progress bar and percentage.

## Financial behavior

- Contributions allocate money from an owned wallet of the same currency. They
  debit the wallet and credit the goal atomically; no bank transfer is initiated.
- Goals use a fixed currency. New goals default to the account base currency.
  VND/JPY use whole amounts; other supported currencies accept two decimal places.
- Wallet totals include savings balances, including achieved and cancelled goals.
  A deposit from a counted wallet preserves net worth. Allocating money from a
  wallet excluded from totals makes that money counted in savings.
- Contributions do not create income/expense transactions or count as spending in
  budgets/reports. There is no withdrawal operation in this feature.
- Reaching or exceeding the target automatically marks a goal achieved. Raising
  the target reopens an achieved goal; lowering it to the saved amount completes
  an active goal. Cancelled goals remain cancelled until explicitly resumed.
- Cancelling retains money and history; it does not refund the source wallet.
  Only a goal with zero savings and no contributions can be deleted. A wallet with
  contribution history cannot be deleted while the history references it.

## API

All routes require JWT authentication and are scoped to the authenticated owner.
Resource IDs belonging to another user return 404.

| Route under `/api/v1/savings-goals` | Input / behavior |
| --- | --- |
| `GET /` | List owned goals with progress, remaining amount and contribution count |
| `POST /` | `name`, positive `targetAmount`, optional nonnegative `currentAmount`, `currency`, ISO `targetDate` |
| `GET /:id` | Goal, `openingAmount`, and all contributions with source-wallet ID/name |
| `PUT /:id` | Optional `name`, `targetAmount`, `status`, `targetDate`; `null` clears the date |
| `DELETE /:id` | Delete an unfunded goal without history |
| `POST /:id/deposit` | `walletId`, positive `amount`, UUID v4 `requestId`, optional `note` |
| `GET /:id/contributions` | Entire contribution history ordered by date then ID descending |

New deposits require a unique request UUID. Reuse the same UUID and payload after
an uncertain response: the server returns the existing contribution without a
second debit, even if the goal was subsequently achieved/cancelled. Different
payloads using the same UUID return 409. A locked goal row serializes deposits,
edits and deletes; a conditional wallet debit prevents concurrent requests from
overspending. All amounts use database decimals. Names are trimmed and limited to
100 characters, notes to 500, and amounts to 999999999999.

The app retains an unconfirmed deposit and its UUID when the dialog is reopened
within the current signed-in session. Inputs stay fixed while retrying. After an
app restart or signing out, inspect the refreshed history before starting another
contribution. Savings requests require a network connection and are not added to
the personal transaction offline queue.

## Deployment and validation

Apply `20261208000000_savings_goals` with `npx prisma migrate deploy` in `backend`,
then run `npx prisma generate`. Existing goals retain their balances and receive
VND, matching the original API's denomination. Existing contributions keep a null
request ID. Backups include the new fields through the existing data export/import.
Do not serve the new code against an unmigrated database.

Run `npm run build`, `npm test -- --runInBand`, and
`npm run test:savings:integration` in `backend`. The integration test requires local
PostgreSQL with permission to create a temporary database, configured through
`SAVINGS_TEST_DATABASE_URL` or `DATABASE_URL`. It builds the old schema, seeds a
legacy goal, applies the actual migration and checks ownership, validation,
concurrent deposits, idempotent retries, exact decimal amounts, status transitions,
complete history and preserved net worth. It drops only its unique temporary
database; it leaves the application database untouched.

Run `flutter analyze` and `flutter test` in `frontend_app`. The savings widget suite
covers creation, filtering, full history, privacy, editing/clearing dates, insufficient
funds, same-currency selection, retrying an uncertain request after reopening its
dialog, financial refresh and cancelled-goal behavior.
