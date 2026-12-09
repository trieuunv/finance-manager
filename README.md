# 💰 Finance Manager - Phần Mềm Quản Lý Chi Tiêu Cá Nhân

> **Finance Manager** là ứng dụng quản lý tài chính cá nhân đa nền tảng (Mobile/Web), hỗ trợ ghi chép thu chi siêu tốc dưới 5 giây, theo dõi đa ví/tài khoản, thiết lập ngân sách thông minh và phân tích báo cáo trực quan.

---

## 🌟 Tính Năng Nổi Bật

- ⚡ **Ghi Chép Siêu Tốc (Fast Entry)**: Giao diện tối ưu thao tác 1-tap, tích hợp bàn phím tính toán trực tiếp.
- 💳 **Quản Lý Đa Ví (Multi-Wallet)**: Theo dõi đồng thời Tiền mặt, Ngân hàng (VCB, TCB...), Ví điện tử (Momo, ZaloPay) và chuyển khoản nội bộ.
- 🎯 **Ngân Sách Thông Minh (Smart Budgeting)**: Tự động cảnh báo khi chi tiêu chạm ngưỡng **80% (Cảnh báo vàng)** và **100% (Cảnh báo đỏ)**.
- 📊 **Báo Cáo Trực Quan (Visual Analytics)**: Biểu đồ tròn cơ cấu chi tiêu và biểu đồ xu hướng thu/chi theo tháng.
- 🔄 **Offline-First & Sync**: Cho phép tạo giao dịch cả khi không có mạng, tự động đồng bộ lên cloud khi online.

---

## 🏗️ Kiến Trúc & Công Nghệ (Tech Stack)

```mermaid
graph TD
    Client[Flutter App - iOS / Android / Web] <-->|REST API + JWT| Backend[NestJS Backend API]
    Backend <--> DB[(PostgreSQL Database)]
    Client <-->|Local Storage| OfflineDB[(SQLite / Hive Local)]
```

- **Frontend App**: [Flutter](https://flutter.dev/) (Dart) - Nền tảng di động & web đa trải nghiệm.
- **Backend API**: [NestJS](https://nestjs.com/) (TypeScript) - RESTful API kiến trúc Modular Clean Architecture.
- **Database**: PostgreSQL (Server) & SQLite (Mobile Client Offline Storage).
- **Authentication**: JWT (JSON Web Token), OAuth2 / Google Sign-In.

---

## 📂 cấu trúc thư mục dự án


```text
finance-manager/
├── backend/            # Mã nguồn NestJS RESTful API Backend
├── frontend_app/       # Mã nguồn ứng dụng Flutter Mobile & Web
└── documents/          # Thư mục chứa trọn bộ Tài liệu Sản phẩm & Kỹ thuật
    ├── 01-Product-Discovery.md
    ├── 02-Product-Requirements-Document-PRD.md
    ├── 03-Requirements-Analysis.md
    ├── 04-User-Stories-Acceptance-Criteria.md
    ├── 05-Feature-Specifications.md
    ├── 06-AI-in-Requirement-Analysis-and-Product-Management.md
    └── README.md
```

---

## 📚 Bộ Tài Liệu Kỹ Thuật & Thiết Kế Sản Phẩm

Toàn bộ tài liệu phân tích kỹ thuật và sản phẩm được lưu trữ chi tiết trong thư mục **[`documents/`](documents/README.md)**:

| STT | Tài Liệu | Nội Dung Chính |
|-----|----------|----------------|
| 1 | 🔍 **[01. Khám Phá Sản Phẩm](documents/01-Product-Discovery.md)** | Tầm nhìn, Sứ mệnh, Pain Points, Personas, Phân tích đối thủ & OKRs/KPIs. |
| 2 | 📋 **[02. Tài Liệu Yêu Cầu Sản Phẩm (PRD)](documents/02-Product-Requirements-Document-PRD.md)** | Scope v1.0 vs v2.0, 12 Yêu cầu Chức năng & Yêu cầu Phi chức năng. |
| 3 | 🧠 **[03. Phân Tích Yêu Cầu](documents/03-Requirements-Analysis.md)** | Luồng nghiệp vụ Sequence/Flowchart, Use Case, Mô hình Dữ liệu ERD & Traceability Matrix. |
| 4 | ✍️ **[04. User Stories & Acceptance Criteria](documents/04-User-Stories-Acceptance-Criteria.md)** | Danh sách User Stories chi tiết kèm Tiêu chí chấp nhận dạng **Given-When-Then** (BDD). |
| 5 | ⚙️ **[05. Đặc Tả Tính Năng](documents/05-Feature-Specifications.md)** | Đặc tả UI/UX, Logic nghiệp vụ, Chi tiết RESTful API Contracts & Error Codes. |
| 6 | 🤖 **[06. AI trong Phân Tích Yêu Cầu & Quản Trị Sản Phẩm](documents/06-AI-in-Requirement-Analysis-and-Product-Management.md)** | Phương pháp luận ứng dụng AI trong quy trình Discovery, PRD, Modeling, BDD User Stories và API Design. |

---

## 🚀 Hướng Dẫn Cài Đặt & Khởi Chạy (Getting Started)

### 1. Khởi chạy Backend (NestJS)
```bash
cd backend
npm install
npm run start:dev
```
Backend API sẽ chạy tại: `http://localhost:3000`

### 2. Khởi chạy Frontend App (Flutter)
```bash
cd frontend_app
flutter pub get
flutter run
```

---

## 📜 Giấy Phép & Tác Giả
- **Dự án**: Finance Manager


## Notification reminders

The notification center supports entry reminders, bill/subscription schedules, debt due dates, recurring transactions, and the existing 80%/100% budget thresholds. Device schedules use the selected IANA time zone and quiet hours. Lock-screen content stays generic; tapping a notification fetches its current target through the authenticated API.

Run the new database migration with `cd backend && npx prisma migrate deploy`. Local notifications work without Firebase. To enable push, set `FCM_ENABLED=true`, set `FCM_PROJECT_ID`, and provide Firebase Admin Application Default Credentials (for example `GOOGLE_APPLICATION_CREDENTIALS` in a server secret mount). Never commit service-account keys. For Flutter builds, pass `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, and `FIREBASE_PROJECT_ID` with `--dart-define`; web builds also need `FIREBASE_VAPID_KEY`. iOS may also need `FIREBASE_IOS_BUNDLE_ID`. Reopen the app periodically so changed schedules are reconciled across devices.

## Onboarding, themes, and localization

New accounts can name their first wallet, choose a base currency, and set an opening balance. Profile and onboarding offer light/dark/system themes and English/Vietnamese, with persisted device preferences, localized date/amount formats, responsive navigation, and explicit error/retry states. Financial changes refresh all mounted tabs without losing their filters.

See [user experience and rollout](documents/user-experience.md) for API behavior, migration requirements, and validation. Run `npm run test:onboarding:integration` in `backend` for isolated PostgreSQL checks and `flutter test` in `frontend_app` for UI checks.

## Admin platform

The platform provides database-backed USER/ADMIN/SUPER_ADMIN roles, protected
administration APIs, and a Flutter management portal. Eligible administrators can
open **Home → Options → Management portal** to view operational metrics and manage
accounts, system categories, exchange rates, and audit history.

Users can submit and track support and personal-data requests from **Home → Options
→ My requests**. Administrators triage, assign and respond to them in the portal's
**Support and personal data** section. Apply migration
`20261207000000_service_requests` before enabling this version. See
[Admin platform](documents/admin-platform.md) for permissions, endpoints, migration,
and explicit initial-administrator bootstrap.

## Savings goals

Create savings goals, allocate funds from a same-currency wallet, and view the full
contribution history from **Home → Savings goals**. Progress and goal statuses update
automatically, while savings stay included in net worth. Apply migration
`20261208000000_savings_goals` before running this version. See
[savings goals](documents/savings-goals.md) for behavior, API contracts and validation.

## Debts and loans

Track borrowed and lent balances, record partial repayments, and view the full
payment history from **Home → Debts and loans**. Wallet movements are atomic,
retries are idempotent, and full repayment automatically settles the balance.
Outstanding loans and debts are included in net worth. Apply migration
`20261208010000_debts_loans` before running this version. See
[debts and loans](documents/debts-loans.md) for behavior, API contracts and validation.

## Recurring transactions

Create daily, weekly, monthly or yearly income/expense schedules with time zones,
pause/resume them and view successful/failed execution history from
**Home → Recurring transactions**. Manual execution and background workers share
atomic, duplicate-safe booking. Apply `20261208020000_recurring_history` before
running this version. See [recurring transactions](documents/recurring-transactions.md)
for calendar behavior, retry rules, API contracts and validation.

## Transaction search

Transaction history also supports advanced date/amount/currency filters, stable
date/amount sorting, and named searches saved to each account. See
[transaction search](documents/transaction-search.md) for usage, API contracts,
the `20261204000000_saved_searches` migration, and validation commands.

## Family / Groups

Open **Trang chủ → Gia đình & Nhóm** to create a shared space. Each group has one currency, shared funds, monthly budgets, equal expense splits, settlement suggestions, partial repayments, and an activity history. Invitations appear in the recipient's app, expire after seven days, and require a verified email to view or accept. No invitation email is sent automatically.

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
