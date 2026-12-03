# Data portability and account deletion

## Transaction exports

`GET /api/v1/data/transactions/export` exports only transactions owned by the authenticated user. Query filters are optional: `format=csv|xlsx|pdf`, `startDate`, `endDate`, `walletId`, `categoryId`, and `type`. Dates are ISO dates (`YYYY-MM-DD`); the end date includes that whole day. Each row includes the transaction amount and source currency, and for transfers the destination amount and destination currency. CSV is UTF-8 with a BOM and RFC-style quoted cells. Text values beginning with spreadsheet formula markers (`=`, `+`, `-`, `@`, tab, or carriage return) are prefixed with an apostrophe.

The Flutter profile screen can export CSV, Excel, and PDF by date range and wallet. The PDF embeds Inter regular with Vietnamese glyph coverage; its font is under SIL OFL 1.1 in `backend/assets/fonts/OFL.txt`.

## CSV statement import

Choose the destination wallet and map date, amount, and optional type, note, and category columns in the preview dialog. Select `YYYY-MM-DD`, `DD/MM/YYYY`, or `MM/DD/YYYY`, and select the decimal separator (`1,234.56` or `1.234,56`). `CREDIT`, `THU`, and `DEPOSIT` map to income; `DEBIT`, `CHI`, and `WITHDRAWAL` map to expense. A missing type column defaults to expense. A mapped category must match an existing category name in the account. Imported values use the selected wallet currency.

The preview validates every row. If any row is invalid, the import is rejected as a whole. For each wallet, rows with the same normalized transaction date, type, amount to two decimals, and trimmed note are duplicates; repeats in the same file and rows already in that wallet are skipped. An import executes transaction creation and wallet balance changes in one serializable database transaction. Expense imports that would make a wallet balance negative are rejected without partial writes. Transfers are not created from statement CSVs.

## Backup and restore

`GET /api/v1/data/backup` downloads a JSON document with `format=finance-manager-backup`, `version=1`, the export time, user-owned financial records, and a SHA-256 checksum over the serialized `data` object. Passwords, Apple identity, reset tokens, email verification tokens, and session secrets are never included. Shared exchange rates and system records are not copied.

Restore verifies the version, required collections, checksum, and record ownership before writing. `merge` upserts records with matching IDs and retains other current records; `replace` deletes the account's current financial records and then restores the backup. Both operations run in one database transaction. Wallet balances in the backup are authoritative snapshots; restoring historical transactions does not replay their balance effects. Keep the original backup file safe because it contains personal and financial information.

## Account deletion and storage boundaries

Deletion requires the exact account email plus reauthentication with the current password or a fresh Apple identity token from the Apple ID linked to that account. Deletion removes the user and owned wallets, categories, transactions, receipts metadata, tags, budgets, goals/contributions, debts/payments, recurring transactions, split bills/shares, sync logs, and authentication verification/reset records. Deleting the user also invalidates all JWT sessions. Global exchange rates and shared system data are retained.

The current app stores only the login token and cached profile in `SharedPreferences`; both are cleared after server deletion succeeds. Receipt attachments currently store a URL and OCR metadata, not image bytes in this service. The app deletes that metadata, but cannot remove a file hosted by an external URL provider. A managed image store would need a deletion callback before that hosted object can be erased.

Family/Groups records are separate from the personal backup/import format. Restoring or replacing a personal backup does not modify shared resources or grant group access. To delete an account, first transfer ownership of any groups (or delete groups with zero fund balances and settled debts) and settle all group debts. Shared expense and repayment history remains available to the other members; the deleted user's membership is detached and their retained member/activity names become `Thành viên đã xóa`. Pending invitations to the deleted account email are removed. These checks and anonymization run in the account-deletion database transaction.
