# Transaction filters and saved searches

In **Transactions**, combine note text, wallet, category and transaction type with
**Advanced filters** for from/to dates, minimum/maximum amount and source-wallet
currency. Each condition is optional; conditions combine with AND. Remove a range
using its chip, or use **Reset** to clear every filter and restore newest first.
Sorting supports newest/oldest and amount ascending/descending. Equal amounts sort
by newest date, then ID, so repeated requests give a stable order.

Amounts refer to the original, positive transaction amount in the source wallet;
they are not converted. Select a currency for comparisons in the same unit.
Wallet filtering also refers to the source wallet, including transfers. Note
search ignores case. The date picker uses local calendar days, converting their
start/end instants to UTC for requests; the full end day is included. Search input
is debounced by 300 ms and outdated responses cannot replace newer results.

Use **Save search** to name the current complete criteria, including keyword and
sort order. **Saved searches** opens the account's saved list; tap an entry to
apply it. Its menu offers rename and delete. Names must contain 1–80 characters
after trimming and be unique within the account (case-sensitive). Saving the same
name shows an error without overwriting it. Records persist on the server across
sign-ins and devices, and disappear with account deletion. Deleted wallets or
categories remain visible as “No longer available” until that filter is cleared;
they never broaden a saved search silently. These preferences are separate from
personal financial backup/restore and group resources.

## API

All routes below require JWT authentication and are scoped to the current user.

- `GET /api/v1/transactions`: existing `search`, `walletId`, `categoryId`, `type`,
  `startDate`, `endDate`, `limit`, plus `minAmount`, `maxAmount`, `currency`,
  `sortBy=transactionDate|amount`, `sortOrder=asc|desc`.
- `GET /api/v1/transactions/saved-searches`: list own searches.
- `POST /api/v1/transactions/saved-searches`: create `{name, filters}`.
- `PATCH /api/v1/transactions/saved-searches/:id`: replace `{name, filters}`.
- `DELETE /api/v1/transactions/saved-searches/:id`: delete own search.

`filters` accepts the transaction query fields except `limit`. The list envelope
remains `{success: true, data: [...]}`. Sorting defaults to date descending.
`limit`, if supplied, is an integer from 1 through 1000; omitted means no limit,
preserving existing clients. Date-only API bounds use UTC days; timestamps retain
their exact instant. Amount bounds are inclusive, nonnegative, finite, and have at
most two decimals. Invalid dates, reversed ranges, unsupported sort fields and
unknown parameters return 400. A duplicate name returns 409. Updates/deletes of
missing or another user's saved search return 404.

## Rollout and verification

Apply `20261204000000_saved_searches` to an existing PostgreSQL database using
`cd backend; npx prisma migrate deploy; npx prisma generate`. The oldest repository
migration still contains SQLite syntax; fresh PostgreSQL installations need the
baseline described in the project README before later migrations are deployed.

Run `npm run build`, `npm test -- --runInBand`, and
`npm run test:search:integration` in `backend`. The integration test uses
`SEARCH_TEST_DATABASE_URL` (or `DATABASE_URL`) pointing at local PostgreSQL with
permission to create/drop temporary databases. It applies the actual migration
over a pre-feature baseline and tests combined criteria, full-day boundaries,
stable sorting, validation, persistent CRUD, account isolation and cascading
deletion, without changing the application database.

In `frontend_app`, run `flutter analyze` and `flutter test`. Search tests cover
localized validation, request serialization, saved-search CRUD and restore,
debouncing, stale response handling, and recovery from errors.
