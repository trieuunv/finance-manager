# Recurring transactions, schedules and execution history

Open **Home → Recurring transactions** or **Options → Recurring transactions**.
Create an income or expense schedule with a name, wallet, matching category,
amount, daily/weekly/monthly/yearly frequency, local start date/time, IANA time
zone, optional inclusive end date and note. The form defaults to
`Asia/Ho_Chi_Minh`; API callers omitting the zone use UTC. Creation does not move
money immediately. A past start date makes missed occurrences eligible for catch-up.

The list filters active, paused and finished schedules and income/expense type.
Details show the next occurrence in the schedule's zone, due status, wallet,
category, amount and execution history. Each attempt retains its scheduled instant,
actual attempt instant, manual/automatic source, amount, currency, wallet/category
names, note and success/failure reason. History is paginated in descending attempt
date/ID order, 30 rows at a time, with a retryable **Load older executions** action.
English/Vietnamese, localized amounts/dates, amount privacy, dark mode, narrow
layouts and refresh/error states are supported. Notification links open these details.

## Schedule behavior

- The server checks due schedules every minute while it is running. Execution can
  occur after the scheduled minute because of downtime, workload or earlier failed
  occurrences. It does not initiate a bank transfer or payment to a third party.
- Monthly/yearly dates stay anchored to the original local day. January 31 clips
  to February's last day and returns to March 31; February 29 returns in leap years.
  Daily/weekly schedules keep their wall-clock time across DST. A nonexistent local
  time shifts forward through the gap; an ambiguous later occurrence uses the
  earlier offset. The explicitly supplied first instant is preserved.
- The end instant is inclusive. The form chooses the end of the selected local
  date. Schedules finish after their last eligible occurrence. Pausing retains the
  pending occurrence and history; resuming catches up eligible missed occurrences.
- Changing the start instant, frequency or zone reschedules from the next future
  occurrence. Other edits preserve the pending occurrence. All edits require the
  current `version`; stale edits return 409. Extending a finished schedule's end date
  permits it to be resumed. Existing financial history remains unchanged.
- A pass examines at most 200 schedules and books at most 31 occurrences per
  schedule. Ordering prioritizes schedules least recently attempted. Further
  backlog is processed on later passes. Suspended accounts are excluded from
  automatic execution. A failed occurrence is retained; automatic retries wait at
  least 15 minutes, while a manual retry can run immediately.

## Financial consistency and retries

Only **Run due occurrence** can be triggered manually; future, paused or finished
occurrences cannot be booked early. Confirmation displays the amount and scheduled
time. The request supplies the expected occurrence, schedule version and UUID v4
request ID. Replaying that request returns its original result, including a recorded
failure, even after the schedule advances or pauses. A fresh retry after a confirmed
failure uses a new request ID. Stale occurrence/version conflicts confirm that the
submitted occurrence was not booked under that request ID and require a refresh.

A locked schedule row serializes edits, deletes and execution across manual actions
and multiple workers. A unique successful occurrence key and unique execution
transaction ID provide additional duplicate protection. The transaction write,
conditional wallet debit/credit, successful history entry and schedule advance commit
atomically. Expenses require sufficient funds. Income cannot overflow the wallet's
decimal balance. Amounts use exact database decimals and the wallet currency's
precision. Currency is fixed for a schedule; another wallet must use that currency.
Wallet currency cannot change while any schedule references it.

Failed business attempts do not create transactions, change the balance or advance
the occurrence. They record a reason such as insufficient funds or an unavailable
category. Unexpected booking errors roll back before a best-effort failed-history
write; database outages can also prevent this diagnostic write. Operational run
metrics remain available through the existing monitoring feature.

Generated transactions use the **scheduled date** and participate in ordinary
income/expense reports and budgets. Their later editing/deletion follows the existing
ledger behavior. Execution history retains its original snapshot; deleting the ledger
transaction clears its history link without making the schedule run it again.
Schedules with history cannot be deleted; pause them instead. Wallet deletion is
blocked while schedules still reference that wallet.

The app keeps unconfirmed creation/execution payloads in memory for the signed-in
session. Reopening the form/page restores the same request for retry. Account changes
clear pending requests and stale responses are discarded. After app restart/sign-out,
review the refreshed schedule and history before submitting again. Scheduling and
manual execution require a connection and do not use the offline transaction queue.

## API

All routes under `/api/v1/recurring-transactions` require JWT authentication and
owner-scoped access; another user's schedule/history returns 404.

| Method/path | Contract |
| --- | --- |
| `GET /` | List schedules, computed status and execution count |
| `POST /` | Required `walletId`, `categoryId`, positive `amount`, `type` (`INCOME`/`EXPENSE`), ISO `startDate`, UUID v4 `requestId`; optional `name`, `note`, `frequency`, IANA `timeZone`, nullable `endDate` |
| `GET /:id` | Schedule details with wallet/category summaries and execution count |
| `PUT /:id` | Required current `version`; optional editable creation fields except `requestId`, plus `isActive`; `endDate: null` clears the end |
| `DELETE /:id` | Delete a schedule with no attempt history |
| `POST /:id/execute` | UUID v4 `requestId`, expected ISO `scheduledFor`, current `version`; returns `execution`, current `schedule`, `replayed` |
| `GET /:id/executions` | Up to 30 attempt snapshots and `nextCursor`; supply `?cursor=...` for older rows |

Datetime inputs must include `Z` or an explicit numeric offset. End must not precede
start. New schedules accept active owned/system categories of the same income/expense
type; unavailable categories also block execution. Names are trimmed, nonempty and
at most 100 characters; notes are trimmed and at most 500. Amounts are at most
999999999999; VND/JPY use whole units, other supported currencies use two decimals.

## Deployment and validation

Apply `20261208020000_recurring_history` with `npx prisma migrate deploy` in
`backend`, then run `npx prisma generate` before serving this version. Existing
schedules retain their amount, next instant and start/end dates, receive UTC and
their wallet's currency, and have no fabricated historical entries. Request IDs
remain null for old schedules. Old backups without execution arrays remain supported.
New backups include attempt snapshots; restore checks schedule and transaction
ownership and restores history after ledger transactions.

Run `npm run build`, `npm test -- --runInBand`, and
`npm run test:recurring:integration`. Integration uses a unique temporary local
PostgreSQL database configured through `RECURRING_TEST_DATABASE_URL` or `DATABASE_URL`.
It builds the old schema, seeds a schedule and applies the real migration, then
checks ownership, validation, pause/resume, catch-up, exact cents, replay, concurrent
workers/manual execution, insufficient funds, rollback, immutable history,
pagination and backup/restore. It leaves the application database untouched.

Run `flutter analyze` and `flutter test` in `frontend_app`. The widget suite covers
localized creation, status filtering, history pagination/retry, privacy, failed
execution retries, unconfirmed creation/execution recovery, exact date preservation,
end-date clearing, pausing, early-execution prevention and account/session reset.
