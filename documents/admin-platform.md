# Admin platform: RBAC and protected APIs

This backend foundation exposes administration through the existing JWT/device
session authentication. Roles are stored on the user row, loaded on every
authenticated request, and returned by registration, sign-in and `/auth/me`.
The Flutter application includes a management portal with an operational dashboard,
account management, shared categories, exchange rates, support/personal-data requests
and audit history.
System monitoring adds execution histories, worker freshness and synchronization
results.

## Management portal

Sign in with an active, verified ADMIN or SUPER_ADMIN account, then open
**Home → Options → Management portal**. Older cached profiles default to USER;
the menu entry is a navigation hint, and `/admin/me` checks current permissions
before any administrative data is loaded. The first administrator must still be
bootstrapped as described below, then sign in again.

Wide screens use a sidebar; small screens use a scrollable navigation drawer.
The portal follows the app's English/Vietnamese and light/dark preferences. User,
category and audit lists use server pagination. Account search supports name/email,
role, status and email verification; an exact account ID can also be searched.
Account order supports newest, oldest and name in either direction, with an ID
tie breaker. Category filters support name, type, archive state and roots.
Filters and page selection survive switching between sections and normal refreshes.

Account actions respect the server's permission/target-role policy; self-modification
and ADMIN management of other administrative accounts are unavailable in the UI.
Changes require a confirmation with a 3–500-character reason. Shared category roots
can be created from the toolbar; use an active root's menu to create its children.
Existing categories keep their type and parent. Rates support up to six localized
decimal places; editing preserves the currency pair and effective date. Administrative
rate history is paginated, with currency-pair and inclusive effective-date range
filters, so older records remain accessible beyond the legacy 200-record limit.
Category and rate edits submit `expectedUpdatedAt`; a stale version returns 409
without a write or audit event. The form requires reloading before another attempt.
Restoring a category root keeps its children archived until explicitly restored.

### Account management and suspension

Open an account's details to view current metadata and its paginated action history
(five events per page), including the actor ID, timestamp, reason and status before
and after suspension/reactivation. Actions are also available directly from details.
ADMIN can edit USER display names; SUPER_ADMIN can edit other accounts. Self-service
profile/security settings handle the operator's own account. Administrative edits
accept only `fullName` and a reason; emails, passwords and verification/MFA state
cannot be changed through this endpoint. Name edits preserve sign-in sessions and
record `USER_PROFILE_UPDATED` with the changed field name, without retaining old/new
personal names in audit history.

The portal submits `expectedUpdatedAt` for name edits and status changes, together
with `expectedStatus` for suspension/reactivation. The API checks these inside the
administrative transaction and returns 409 when the view is stale, without changing
the account, revoking sessions or creating an audit event. A conditional update also
detects concurrent self-service profile edits. These fields are optional for existing
API clients. The portal locks a conflicting form until the operator closes it and
reloads data; it does not resubmit a stale operation. Reopening an account never
restores old credentials or device registrations; the user must sign in again.

Every navigation, manual refresh and app resume rechecks administrative access.
Automatic refresh runs once per minute while the portal is foreground and current,
and can be paused in Options. Data and open forms are removed when access validation
fails; administrative records are held in memory, not written to device preferences.
Network failures during writes do not cause automatic resubmission. The form is
locked until the operator closes it and checks refreshed data/audit history.

## Operational dashboard

`GET /admin/operations?days=7|30|90` requires `overview:read`, returns `no-store`,
and aggregates existing records without a new schema migration. The response's
`generatedAt` identifies its snapshot. Daily signup and administrative-action
series contain every selected UTC day, including zero days; today is incomplete.
The UI renders both an interactive chart and an expandable table of those values.

Point-in-time counters include valid sign-in sessions, ACTIVE unverified users,
ACTIVE MFA-enabled users and active recurring schedules whose next date is due.
A valid session must be unexpired/unrevoked, match the account's current session
version and ACTIVE status, and have completed MFA when that account requires it.
Raw SQL date bounds explicitly use UTC timestamps so counts are independent of
the database session time zone. Daily totals and their underlying rows are read
in a repeatable-read transaction.

Notification counters group delivery rows whose non-cancelled event is scheduled
within the selected window, up to the snapshot time. `UNKNOWN`, `RETRY`, `EXPIRED`
and `UNCONFIGURED` form the **Needs review** group; other groups are pending,
sending, sent, local, skipped and other. These are record states, not a worker
heartbeat, provider uptime measurement or promise of successful delivery. Due
recurring counts likewise do not represent an execution history. No message
bodies, push tokens, session credentials or personal financial amounts are exposed.

## System monitoring

Open **Management portal → System monitoring** with `monitoring:read` (ADMIN and
SUPER_ADMIN). The page includes job failures, job execution history, recurring
schedules, synchronization results and notification delivery issues. Histories
support 7/30-day windows, source/status filters and server pagination. The portal's
existing foreground refresh, access revalidation and English/Vietnamese settings
also apply here. Changing a filter returns to page one.

Server-owned `operational_runs` rows record scheduled recurring executions,
notification worker passes, CSV imports and backup restores. They contain source,
start/finish timestamps, outcome, processed/skipped/failed counts and a fixed error
code. A notification pass counts synchronized accounts, a recurring pass counts
booked occurrences, CSV imports count rows, and a restore counts one completed
operation. Expected duplicate CSV rows are skipped without marking the run failed.
Insufficient balance marks a recurring pass as needing review. Mixed successes and
failures are `PARTIAL`; all failed attempts are `FAILED`. An unfinished run remains
`RUNNING`, including after an interrupted server process; its completion is never
assumed. Already-running passes are not recorded twice by the local overlap guard.

Worker status is based on the latest observed pass across server instances, not a
provider health check. A pass older than five minutes for notifications or two
hours for recurring execution is `STALE`. A worker with no observations is
`UNOBSERVED`. A recent completed success is `HEALTHY`; recent failures/partial
passes need attention. Recurring schedules expose only their opaque ID, frequency,
active/due state and dates. Due means active with a next date at or before the
snapshot; it does not assert that a financial transaction has been booked.

Delivery issues include `UNKNOWN`, `RETRY`, `EXPIRED`, `UNCONFIGURED`, pending
deliveries with previous attempts, and `SENDING` rows in flight for over five
minutes. Cancelled events and events scheduled outside the selected lookback are
excluded. Unknown outcomes do not trigger an administrative resend; the worker's
existing delivery/duplicate protections remain in charge. Only delivery IDs,
categories, states, attempt counts and dates are exposed.

These records never store request bodies, exception messages, transaction amounts,
names, credentials, push tokens or device identifiers. Imported personal
`syncAuditLogs` are not treated as trusted worker observations. Monitoring writes
are best effort: a telemetry storage failure is logged and does not change the
financial operation's result. Database outages may therefore leave gaps or
unfinished runs. Reads fail visibly rather than claiming that missing data is a
healthy state. Metadata older than 30 days is removed daily at 03:00 server time;
API history windows exclude older records even before cleanup runs. Monitoring
records are excluded from personal backups and cannot be edited through the API.

| Method and route | Purpose |
| --- | --- |
| `GET /admin/monitoring?days=7\|30` | Snapshot, run counters, due schedules and worker freshness |
| `GET /admin/monitoring/runs` | Paginated runs; `days`, `kind=jobs\|sync`, `source=RECURRING\|NOTIFICATIONS\|CSV_IMPORT\|BACKUP_RESTORE`, `status=RUNNING\|SUCCEEDED\|PARTIAL\|FAILED`, `attention=true\|false` |
| `GET /admin/monitoring/recurring` | Paginated schedule metadata; `state=due\|active\|paused` |
| `GET /admin/monitoring/deliveries?days=7\|30` | Paginated notification delivery issues |

All routes require the existing JWT, administrator and permission guards and return
`Cache-Control: no-store`. Counts/lists use repeatable-read snapshots. Apply
`20261206000000_operational_monitoring` before starting this version of the backend:

```powershell
cd backend
npx prisma migrate deploy
npx prisma generate
npm run build
```

The admin integration test applies the actual migration to its isolated database
and checks both administrative roles, ordinary/unauthenticated denial, pagination,
filter validation, worker freshness, actual scheduled execution and balance skips,
rejected restores, retention and metadata privacy. Unit tests also cover partial
worker failures, overlap guard release and telemetry storage failures. Portal tests
cover monitoring filters, pagination, small screens with large text, localization
and access loss.

## Support and personal-data requests

Users open **Home → Options → My requests** to submit a support, personal-data
export or account-deletion request and read its latest response. The profile
button opens the existing authenticated data tools. Personal-data requests require
a verified email; ordinary support remains available before verification.
Subjects accept 3–150 characters and descriptions accept 10–5,000 characters after
trimming. Do not include passwords, verification codes or payment-card details.
New submissions are blocked while an account has ten OPEN/IN_PROGRESS requests.

Administrators open **Management portal → Support and personal data**. Both ADMIN
and SUPER_ADMIN have `requests:read` and `requests:manage`. The queue supports
server pagination, type/status filters, assignment to the current operator,
unassigned requests and subject/request-ID/account-ID search. Filters survive
section changes. Lists omit descriptions and responses; details expose only the
submitted content, response, opaque account/operator IDs and workflow metadata.
No financial records or credentials are added to these administrative responses.

Requests start OPEN. Operators can take ownership, move a request to IN_PROGRESS,
provide a response, and close it as RESOLVED or REJECTED. Closing requires a fresh
3–5,000-character response. Closed requests must first be reopened to IN_PROGRESS
before further edits. The latest response remains visible when reopening.
Operators may take over a request assigned to another operator. Every change
requires a 3–500-character audit reason and the current integer `expectedVersion`.
Stale writes return 409 without changing data or recording an event. Audit and
workflow changes commit atomically, and actor role/session validity is rechecked
inside the administrative transaction.

This is a request-handling workflow: RESOLVED records the operator's handling and
response. It does not run an export or delete an account. Operators can provide
instructions for the existing self-service profile data tools; account deletion
continues to require the account owner's existing credential confirmation and
group/administrative-role checks. No email, attachment or download link is sent
by this workflow. Requests and responses remain online, are not saved in device
preferences, and are excluded from personal backup/restore.

| Method and route | Purpose |
| --- | --- |
| `POST /requests` | Submit `{clientRequestId, type, subject, description}`; `clientRequestId` is a UUID v4 |
| `GET /requests` | Paginated requests belonging to the current account |
| `GET /requests/:id` | Own request details; other owners' IDs return 404 |
| `GET /admin/requests` | Administrative queue; `page`, `limit`, `type`, `status`, `assignment=mine\|unassigned`, `search` |
| `GET /admin/requests/:id` | Administrative request details |
| `PATCH /admin/requests/:id` | `{expectedVersion, status, reason, response?, takeOwnership?}` |

Types are `SUPPORT`, `DATA_EXPORT` and `ACCOUNT_DELETION`; statuses are `OPEN`,
`IN_PROGRESS`, `RESOLVED` and `REJECTED`. Own list routes also accept type/status
and search filters. All routes use `/api/v1`, JWT/device-session authentication
and `Cache-Control: no-store`. Unsupported fields and invalid enum values are
rejected. Intake retries with the same account, UUID and content return the same
request, even after closure; reusing that UUID with different content returns 409.
The ten-open-request limit is serialized per account, including concurrent intake.

Changes record `SERVICE_REQUEST_UPDATED` under audit target type `SERVICE_REQUEST`,
including status, assignee ID, version and whether the response changed. Request
subjects, descriptions and responses are excluded from permanent audit snapshots.
Audit reasons should describe the handling action without copying personal content.
Account deletion cascades to that account's submitted requests and their responses;
administrative audit history retains only its existing bounded workflow metadata.
Otherwise request retention is deployment-managed; no automatic expiry is applied.

Apply `20261207000000_service_requests` with `npx prisma migrate deploy`, regenerate
the Prisma client and rebuild the backend before using this feature. The admin
integration fixture applies this actual migration to its disposable PostgreSQL
database. It checks intake idempotency, owner isolation, both administrative roles,
validation, filtering, pagination, verification, open-request limits, concurrent
updates, stale versions, audit rollback/privacy and deletion cleanup. Portal tests
cover submission, response visibility, workflow updates, conflicts, localization,
small screens with large text and revocation while a form is open.

## Roles and permissions

| Capability | USER | ADMIN | SUPER_ADMIN |
| --- | --- | --- | --- |
| Personal and group features with existing ownership checks | Yes | Yes | Yes |
| Administrative overview, account metadata, audit history | No | Yes | Yes |
| Monitor failures, recurring jobs and synchronization | No | Yes | Yes |
| Submit and read own support/personal-data requests | Yes | Yes | Yes |
| Read, assign and respond to the administrative request queue | No | Yes | Yes |
| Correct account display names with an audit reason | No | USER targets only | Other accounts |
| Create/edit/archive shared system categories; update global rates | No | Yes | Yes |
| Suspend/reactivate accounts; revoke their sessions | No | USER targets only | Other accounts |
| Assign USER, ADMIN or SUPER_ADMIN | No | No | Other accounts |

Administrative access also requires an ACTIVE account and a verified email. All
existing MFA checks remain enforced when enabled. The API does not require MFA
enrollment as an additional condition. Roles in JWT claims, request bodies,
profile updates, registration or personal backups never grant privileges.
The former `ADMIN_EMAILS` runtime allowlist no longer grants access.

`AdminGuard` gates administrative identities. `PermissionsGuard` requires explicit
`@RequirePermissions` metadata and denies methods with no declared permission.
The role-to-permission mapping is in `backend/src/common/security/permissions.ts`.
New admin handlers must run JWT, admin and permission guards in that order.

Administrative mutations recheck the actor's current database role, verification,
status and live session inside their transaction. They share a PostgreSQL advisory
lock with the operator bootstrap and account deletion, preventing concurrent role
changes from defeating target-role or last-administrator checks.

Users cannot change their own administrative role/status or use admin forced
logout on themselves; their existing self-service security endpoints remain
available. ADMIN cannot manage ADMIN or SUPER_ADMIN targets. Role grants require
an active, verified recipient. Demoting or suspending the last active verified
SUPER_ADMIN is rejected. Administrative accounts must be demoted to USER by
another SUPER_ADMIN before self-service account deletion is allowed.

## Endpoints

Routes below use `/api/v1`. Supply `Authorization: Bearer <accessToken>`.
Missing/expired/revoked/suspended credentials return 401; insufficient role or
permissions return 403; unknown targets return 404; invalid input returns 400.

| Method and route | Purpose |
| --- | --- |
| `GET /admin/me` | Current administrative role and permission identifiers |
| `GET /admin/overview` | User, status, administrator, wallet, transaction and system-category counts |
| `GET /admin/operations` | UTC daily activity, valid sessions and operational counters; optional `days=7\|30\|90` |
| `GET /admin/users` | Paginated metadata; optional `search` (name/email or exact ID), `role`, `status`, `verified=true\|false`, `sort=newest\|oldest\|name_asc\|name_desc` |
| `GET /admin/users/:id` | Account metadata only |
| `PATCH /admin/users/:id` | `{fullName, reason, expectedUpdatedAt?}`; audited display-name correction |
| `PATCH /admin/users/:id/role` | `{role, reason}`; SUPER_ADMIN only |
| `PATCH /admin/users/:id/status` | `{status: "ACTIVE" \| "SUSPENDED", reason, expectedStatus?, expectedUpdatedAt?}` |
| `POST /admin/users/:id/revoke-sessions` | `{reason}`; force sign-out on all devices |
| `GET /admin/categories` | Paginated shared categories; optional `search`, `type=EXPENSE\|INCOME`, `archived=true\|false`, `rootOnly=true\|false`; includes parent ID/name |
| `POST /admin/categories` | `{name, type, parentId?, icon?, color?, reason}` |
| `PATCH /admin/categories/:id` | `{name?, icon?, color?, isArchived?, reason}` |
| `GET /admin/exchange-rates` | Paginated rate history; optional `from`, `to`, `startDate`, `endDate` (inclusive `YYYY-MM-DD`) |
| `POST /admin/exchange-rates` | `{fromCurrency, toCurrency?, rate, effectiveDate?, reason, expectedUpdatedAt?}`; audited create/update by pair and date |
| `GET /admin/audit-logs` | Paginated audit history; optional `actorId`, `actorRole`, `action`, `targetType`, `targetId`, `startDate`, `endDate`, `sort=newest\|oldest` |
| `POST /exchange-rates` | Existing rate payload; now requires `rates:manage` and records an audit event |

List routes accept `page` (default 1) and `limit` (default 20, maximum 100) and
return `{success, data, meta: {total, page, limit, totalPages}}`. Sort order has a
deterministic ID tie breaker. `reason` is trimmed and must contain 3–500 characters.
Unknown fields and unsupported enum values are rejected. Account responses contain
ID, name, email, role/status, verification/MFA booleans and timestamps; they exclude
passwords, secrets, provider subjects, tokens, sessions and financial records.
Administrative responses use `Cache-Control: no-store`.
Rate currency codes are normalized to uppercase and must be three letters. Rates
must be positive, from 0.000001 through 999999999999, with at most six decimal
places. Invalid calendar dates and reversed date ranges return 400. Category
updates also accept optional `expectedUpdatedAt` for stale-write protection.

Suspending/reactivating an account or changing its role increments its session
version, revokes device sessions, removes pending MFA challenges, and disables
push-device registrations in the same transaction. Previously issued access and
refresh credentials stay invalid even after reactivation. Suspended users cannot
sign in, refresh, complete MFA or access existing authenticated personal APIs.
Forced logout preserves ACTIVE status, so the user may sign in again.

System categories always have `userId=null`. A child must belong to an active
system root of the same EXPENSE/INCOME type; private parents and deeper hierarchies
are rejected. Editing cannot move a category or change its type. Archiving a parent
archives its children; restore the parent before restoring a child. Categories are
not deleted, preserving historical financial references and existing personal
category ownership protections.

## Audit behavior

Open **Management portal → Admin audit log** with `audit:read` (ADMIN or
SUPER_ADMIN). Filter by action, actor ID/role and target type/ID, or select an
inclusive UTC calendar-day range. Dates use `YYYY-MM-DD`; reversed ranges and
unsupported filter values return 400. Actor role means the role recorded at the
time of the action. Filters combine with AND. Ordering defaults to newest first;
oldest first is available, with event ID as the timestamp tie breaker. Lists and
counts share a repeatable-read snapshot. Pagination defaults to 20 rows and allows
up to 100 via `limit`; filters reset the portal to page one. Reset also clears the
visible controls. The existing access revalidation, foreground refresh and
English/Vietnamese preferences apply.

Expand an event to inspect its ID, timestamp, actor ID/role, target, reason and
before/after values. Categories, rates and administrative request details also
offer **Change history**, a target-scoped, five-events-per-page dialog with the
same event details. Account details retain their existing action history.
Events remain available by opaque target ID even after the original account or
record no longer exists. Archiving a category root also records an event for each
affected active child, with `sourceCategoryId` linking back to the root. Already
archived children receive no duplicate event.

Migration `20261208000000_admin_audit_history` adds action/target-history indexes
and a PostgreSQL trigger rejecting UPDATE, DELETE and TRUNCATE of audit rows.
Inserts remain permitted. Apply it using `npx prisma migrate deploy`, regenerate
the client with `npx prisma generate`, then rebuild/restart the backend. There is
no automatic audit expiry or API for rewriting history. Database owners can
change schema/triggers; privileged maintenance and retention remain an operator
responsibility. This protection does not claim resistance to a database owner.

`npm run test:admin:integration` applies the actual migration to a disposable local
database and checks combined filters, UTC boundary events, deterministic paging,
both administrative roles, ordinary/anonymous denial and database append-only
protection. It also checks cascade history, atomic audit rollback and retained
history after account deletion. Portal tests cover filter reset, pagination,
target-scoped before/after details and narrow screens with large text.

Role/status changes, forced logout, system-category changes, bootstrap and global
rate writes create audit events atomically with their changes. If audit storage
fails, the write and session invalidation roll back. No-op role/status updates do
not create events. Administrative rate writes require an operator-provided reason.
The legacy `POST /exchange-rates` endpoint retains its payload and uses the fixed
reason `Update global exchange rate` for compatibility.

Audit rows record actor ID/role, action, target type/ID, reason, bounded before/after
values and timestamp. Profile edits store only the changed field name. No API allows editing/deleting these events. They have no
user foreign key, so account deletion does not erase audit history; only opaque
user IDs are retained, without email/name snapshots or financial details. Personal
backup/restore does not grant roles or alter this history. Retention policy for
operator-level database maintenance is deployment-specific.

## Rollout and initial administrator

Apply migration `20261205000000_admin_rbac` to an existing PostgreSQL installation:

```powershell
cd backend
npx prisma migrate deploy
npx prisma generate
npm run build
```

Existing accounts migrate to USER/ACTIVE. No account is promoted by migration,
startup, email allowlist or registration. This repository's oldest migration uses
SQLite syntax; a fresh PostgreSQL deployment needs the baseline described in the
README before later migrations can be deployed.

Create an ordinary account and verify its email through the normal verification
flow. A trusted database operator then runs this explicit command using the server
environment/secret configuration:

```powershell
npm run admin:bootstrap -- --email verified@example.com
```

It promotes that existing ACTIVE, verified account only when there is no active
verified SUPER_ADMIN. It records the bootstrap and revokes old sessions; sign in
again afterwards. Once an active verified SUPER_ADMIN exists, subsequent role grants go
through the protected API. The same explicit operator command can recover role
administration when no ACTIVE, verified SUPER_ADMIN remains. Do not execute it automatically during
deployments, and do not put passwords or tokens in command arguments.

## Validation

Run `npm test -- --runInBand`, `npm run build`, and
`npm run test:admin:integration` in `backend`. The integration test uses
`ADMIN_TEST_DATABASE_URL` (or `DATABASE_URL`) on local PostgreSQL with permission to
create/drop a uniquely named temporary database. It applies the actual RBAC
migration over a pre-feature baseline. It exercises every protected route, role
claims, profile/registration injection, response privacy, bootstrap, session
revocation, suspensions, system category hierarchy, rate writes, audit rollback,
simultaneous SUPER_ADMIN demotions, and audit retention after account deletion.
Rate-history coverage includes pagination past 200 records, inclusive date bounds,
invalid rates and currencies, operator reasons, stale writes and audit rollback.
Category coverage includes stale edits and explicit parent/child restoration.
The application database is untouched.

Frontend validation: `flutter analyze --no-pub --no-fatal-infos` and `flutter test
--no-pub` in `frontend_app`. Portal tests cover server gating, target-role rules,
write validation, uncertain outcomes, access loss with open dialogs, filters,
localization and responsive navigation. The optional `ADMIN_PREVIEW=true`
test define renders fixture-only desktop/mobile screenshots on Windows for visual
review; it does not connect to a real administrative account.
Account coverage includes verification filters, sort orders, profile validation and
permissions, atomic rollback, stale status/profile writes, account-history pagination
on small screens, and suspension/reactivation without restoring old credentials.
