# Finance Manager

> **Finance Manager** is a cross-platform personal and family finance management application (Mobile & Web) built with **Flutter**, **NestJS**, and **PostgreSQL**. It supports fast expense/income logging, multi-wallet tracking, smart budgeting with threshold alerts, savings goals, debts & loans, split bills, recurring schedules, and shared family groups.

---

## Key Features

- **Fast Entry & Smart Categorization**: Log expenses and income quickly with hierarchical parent/child categories and custom color-coded tags.
- **Multi-Wallet & Transfers**: Manage cash, bank accounts, and e-wallets across currencies with net-worth calculation and internal transfers.
- **Smart Budgeting**: Set monthly category budgets with automatic **80% (Warning)** and **100%+ (Danger)** alerts.
- **Visual Analytics & Privacy Mode**: Interactive monthly spending breakdowns, cash-flow reports, and one-tap amount masking (`••••••`) across tabs.
- **Advanced Transaction Search & Filters**: Filter by type, wallet, category, date range, amount range, currency, and tags, with saved searches.
- **Savings Goals**: Track target amounts, allocate funds from same-currency wallets, and inspect full contribution history.
- **Debts & Loans**: Track borrowed and lent balances, record partial repayments atomically, and monitor due dates.
- **Split Bills**: Split shared bills among participants, track each person's share, and record repayments into your wallets.
- **Family & Groups**: Shared group spaces with common wallets, monthly budgets, equal expense splits, settlement suggestions, and role-based permissions.
- **Recurring Transactions**: Automate daily, weekly, monthly, or yearly schedules with time-zone support and execution history.
- **Notifications & Reminders**: Configurable entry, bill, debt, recurring, and budget reminders with quiet hours.
- **Onboarding, Themes & Localization**: Guided first-wallet setup, Light/Dark/System themes, and English/Vietnamese localization.
- **Admin Portal & Service Requests**: Role-based `USER` / `ADMIN` / `SUPER_ADMIN` portal for operational monitoring, system categories, exchange rates, audit history, and support requests.

---

## App Screenshots

> Full demo video: [`ImageApps/app-demo.mp4`](ImageApps/app-demo.mp4)

### Core Finance & Privacy Mode

| Dashboard | Privacy Mode & Budget Alert | Transactions & Search | Wallets & Net Worth |
| :---: | :---: | :---: | :---: |
| ![Dashboard](ImageApps/04-dashboard.jpg) | ![Privacy Mode](ImageApps/05-dashboard-privacy-mode.jpg) | ![Transactions](ImageApps/06-transactions.jpg) | ![Wallets](ImageApps/07-wallets.jpg) |

### Planning, Goals & Shared Expenses

| Budgets & Alerts | Savings Goals | Debts & Loans | Split Bills |
| :---: | :---: | :---: | :---: |
| ![Budgets](ImageApps/08-budgets.jpg) | ![Savings Goals](ImageApps/11-savings-goals.jpg) | ![Debts & Loans](ImageApps/12-debts-loans.jpg) | ![Split Bills](ImageApps/13-split-bills.jpg) |

### Family Groups, Categories, Tags & Onboarding

| Family & Groups | Group Ledger & Settlements | Categories | Onboarding |
| :---: | :---: | :---: | :---: |
| ![Family & Groups](ImageApps/14-family-groups.jpg) | ![Group Detail](ImageApps/15-family-group-detail.jpg) | ![Categories](ImageApps/09-categories.jpg) | ![Onboarding](ImageApps/03-onboarding.jpg) |

Additional screens in [`ImageApps/`](ImageApps): [Login](ImageApps/01-login.jpg), [Register](ImageApps/02-register.jpg), and [Tags Management](ImageApps/10-tags.jpg).

---

## Architecture & Tech Stack

```mermaid
graph TD
    Client["Flutter App (iOS / Android / Web)"] <-->|"REST API + JWT"| Backend["NestJS Backend API"]
    Backend <--> DB[("PostgreSQL Database")]
    Client <-->|"Local Preferences & Secure Storage"| LocalStore[("Device Storage")]
```

- **Frontend**: [Flutter](https://flutter.dev/) (Dart) — cross-platform mobile and web app.
- **Backend**: [NestJS](https://nestjs.com/) (TypeScript) — modular REST API with Prisma ORM.
- **Database**: PostgreSQL 16 (managed via Prisma migrations).
- **Authentication**: JWT access/refresh tokens, session tracking, TOTP 2FA, and Google Sign-In.

---

## Project Structure

```text
finance-manager/
├── backend/            # NestJS RESTful API & Prisma schema/migrations
├── frontend_app/       # Flutter Mobile & Web application
├── documents/          # Product & technical architecture documentation
└── ImageApps/          # App screenshots and demo video
```

### Technical Documentation

Detailed product and engineering specs are available in [`documents/`](documents/README.md):

| # | Document | Summary |
|---|----------|---------|
| 1 | [01. Product Discovery](documents/01-Product-Discovery.md) | Vision, mission, pain points, personas, competitor analysis & OKRs/KPIs |
| 2 | [02. Product Requirements (PRD)](documents/02-Product-Requirements-Document-PRD.md) | Scope v1.0 vs v2.0, functional & non-functional requirements |
| 3 | [03. Requirements Analysis](documents/03-Requirements-Analysis.md) | Sequence/flow diagrams, use cases, ERD & traceability matrix |
| 4 | [04. User Stories & Acceptance Criteria](documents/04-User-Stories-Acceptance-Criteria.md) | BDD user stories with Given-When-Then acceptance criteria |
| 5 | [05. Feature Specifications](documents/05-Feature-Specifications.md) | UI/UX specs, business rules, REST API contracts & error codes |
| 6 | [06. AI in Requirement Analysis](documents/06-AI-in-Requirement-Analysis-and-Product-Management.md) | AI-assisted workflow for discovery, PRD, modeling & API design |

---

## Getting Started

### 1. Backend (NestJS + PostgreSQL)

```bash
cd backend
npm install
npx prisma migrate deploy
npx prisma generate
npm run start:dev
```

The API server runs at `http://localhost:3000/api/v1`.

### 2. Frontend App (Flutter)

```bash
cd frontend_app
flutter pub get
flutter run
```

To target a remote backend (such as Render), pass `API_BASE_URL` via `--dart-define`:

```bash
flutter run --dart-define=API_BASE_URL=https://your-backend-url/api/v1
```

---

## Module Notes & Rollout

### Notification Reminders

The notification center supports entry reminders, bill/subscription schedules, debt due dates, recurring transactions, and the 80%/100% budget thresholds. Device schedules use the selected IANA time zone and quiet hours. Lock-screen content stays generic; tapping a notification fetches its current target through the authenticated API.

Run the database migration with `cd backend && npx prisma migrate deploy`. Local notifications work without Firebase. To enable push notifications, set `FCM_ENABLED=true`, set `FCM_PROJECT_ID`, and provide Firebase Admin Application Default Credentials (for example `GOOGLE_APPLICATION_CREDENTIALS` in a server secret mount). Never commit service-account keys. For Flutter builds, pass `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, and `FIREBASE_PROJECT_ID` with `--dart-define`; web builds also need `FIREBASE_VAPID_KEY`, and iOS may need `FIREBASE_IOS_BUNDLE_ID`. Reopen the app periodically so changed schedules are reconciled across devices.

### Onboarding, Themes & Localization

New accounts can name their first wallet, choose a base currency, and set an opening balance. Profile and onboarding offer Light/Dark/System themes and English/Vietnamese localization, with persisted device preferences, localized date/amount formats, responsive navigation, and explicit error/retry states. Financial changes refresh all mounted tabs without losing their filters.

See [user experience and rollout](documents/user-experience.md) for API behavior, migration requirements, and validation. Run `npm run test:onboarding:integration` in `backend` for isolated PostgreSQL checks and `flutter test` in `frontend_app` for UI checks.

### Admin Platform

The platform provides database-backed `USER` / `ADMIN` / `SUPER_ADMIN` roles, protected administration APIs, and a Flutter management portal. Eligible administrators can open **Home → Options → Management portal** to view operational metrics and manage accounts, system categories, exchange rates, and audit history.

Users can submit and track support and personal-data requests from **Home → Options → My requests**. Administrators triage, assign, and respond to them in the portal's **Support and personal data** section. Apply migration `20261207000000_service_requests` before enabling this version. See [Admin platform](documents/admin-platform.md) for permissions, endpoints, migration, and initial-administrator bootstrap.

### Savings Goals

Create savings goals, allocate funds from a same-currency wallet, and view the full contribution history from **Home → Savings goals**. Progress and goal statuses update automatically, while savings stay included in net worth. Apply migration `20261208000000_savings_goals` before running this version. See [savings goals](documents/savings-goals.md) for behavior, API contracts, and validation.

### Debts and Loans

Track borrowed and lent balances, record partial repayments, and view the full payment history from **Home → Debts and loans**. Wallet movements are atomic, retries are idempotent, and full repayment automatically settles the balance. Outstanding loans and debts are included in net worth. Apply migration `20261208010000_debts_loans` before running this version. See [debts and loans](documents/debts-loans.md) for behavior, API contracts, and validation.

### Recurring Transactions

Create daily, weekly, monthly, or yearly income/expense schedules with time zones, pause/resume them, and view successful/failed execution history from **Home → Recurring transactions**. Manual execution and background workers share atomic, duplicate-safe booking. Apply `20261208020000_recurring_history` before running this version. See [recurring transactions](documents/recurring-transactions.md) for calendar behavior, retry rules, API contracts, and validation.

### Transaction Search

Transaction history supports advanced date/amount/currency filters, stable date/amount sorting, and named searches saved to each account. See [transaction search](documents/transaction-search.md) for usage, API contracts, the `20261204000000_saved_searches` migration, and validation commands.

### Family / Groups

Open **Home → Family & Groups** to create a shared space. Each group has one currency, shared funds, monthly budgets, equal expense splits, settlement suggestions, partial repayments, and an activity history. Invitations appear in the recipient's app, expire after seven days, and require a verified email to view or accept. No invitation email is sent automatically.

| Permission | Owner | Manager | Member |
| --- | --- | --- | --- |
| Read group resources; contribute; record own expenses and repayments | Yes | Yes | Yes |
| Create shared wallets; set budgets; invite/revoke invitations | Yes | Yes | No |
| Edit expense titles | Any | Any | Own |
| Change roles; revoke members; transfer ownership; delete group | Yes | No | No |

Group records stay separate from personal wallets, transactions, reports, and backups. Contributions record funds already deposited; common-fund expenses debit the shared wallet without creating personal debts. Out-of-pocket expenses credit the payer and debit selected participants in exact cents. Budgets include both expense types in the UTC calendar month, and show 80%/100% warnings. Contributions and repayments do not count as spending. Recording a repayment or contribution does not initiate a bank transfer or change a personal wallet. Financial entries are immutable; expense titles can be corrected with actor attribution.

Members must settle their net balance before leaving. An owner can revoke access immediately while preserving historical balances; re-invite a removed debtor to let them record repayment. Owners must transfer ownership before leaving or deleting their account. Account deletion requires settled group balances and anonymizes the member's retained shared history. Only an owner may delete an entire group, and only when every member's balance and all shared wallet balances are zero.

All routes below use `/api/v1/groups` and JWT authentication. Resource IDs are scoped to active group membership on each request; group data is fetched online and not stored in the personal offline queue. Refresh the group screen, or resume the app, to fetch current membership and records.

| Route | Purpose |
| --- | --- |
| `GET/POST /` | List own groups / create group (`name`, `currency`) |
| `GET /invitations`; `POST /invitations/:id/accept`; `DELETE /invitations/:id` | Received invitations, accept, decline |
| `GET/DELETE /:groupId` | Group ledger / delete settled group |
| `GET/POST /:groupId/invitations`; `DELETE /:groupId/invitations/:id` | Manage invitations (`email`) |
| `PATCH/DELETE /:groupId/members/:id` | Set `role` (`MANAGER` or `MEMBER`) / revoke access |
| `POST /:groupId/leave`; `POST /:groupId/transfer-ownership` | Leave / transfer (`memberId`) |
| `POST /:groupId/wallets`; `POST /:groupId/wallets/:id/contributions` | Create (`name`) / fund (`amount`, `requestId`) |
| `PUT /:groupId/budget` | Set budget (`month`, `year`, `limitAmount`) |
| `POST /:groupId/expenses`; `PATCH /:groupId/expenses/:id` | Record expense / edit `title` |
| `POST /:groupId/settlements` | Record repayment (`toMemberId`, `amount`, `requestId`) |

Expense input: `title`, positive `amount` (up to two decimal places), ISO `expenseDate`, UUID `requestId`, and either a shared `walletId` or optional `memberIds` for an equal split (defaults to all active members). The authenticated member records their own payment. Retrying any financial request must reuse its UUID and payload; reusing a key with a different payload returns 409. Group writes lock the group row and commit the ledger, balance change, activity, and idempotency result together.

Apply `20261203000000_family_groups` to an existing PostgreSQL installation with `cd backend && npx prisma migrate deploy`, then run `npx prisma generate`. Validation: `npm test -- --runInBand`, `npm run build && npm run test:groups:integration`, and `cd ../frontend_app && flutter test`. Integration tests create/drop a uniquely named local database, apply the actual group migration over the pre-group schema, and leave the application database untouched. They use `GROUPS_TEST_DATABASE_URL` (or `DATABASE_URL`) and a database user allowed to create temporary databases. The repository's oldest migration uses SQLite syntax; a fresh PostgreSQL installation must baseline the pre-group schema before deploying later migrations, as done by the integration fixture.

---

## License

This project is licensed under the [MIT License](LICENSE) — feel free to use, modify, and distribute with attribution.
