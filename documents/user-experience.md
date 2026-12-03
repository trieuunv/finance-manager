# Onboarding and application preferences

New password and Apple accounts enter first-wallet setup after authentication. Setup names the account's initial empty cash wallet, sets its opening balance and base currency, and marks onboarding complete in one PostgreSQL transaction. An account with no wallets gets one cash wallet. Supported setup currencies are VND, USD, EUR, JPY, GBP, SGD, AUD, and CAD.

`POST /api/v1/auth/onboarding` accepts `walletName`, `baseCurrency`, and `openingBalance`. The balance must be non-negative, at most 999999999999, with at most two decimal places. `POST /api/v1/auth/onboarding/skip` completes onboarding without modifying wallets. Both routes require the current authenticated user; arbitrary account/wallet IDs are rejected. Row locks serialize concurrent setup calls. Once complete, retries return the current profile without repeating financial changes. An opening balance is a wallet balance, not an income transaction.

Setup rejects accounts with multiple wallets or an existing balance/transaction history. Those accounts can skip setup and use the wallet screen. The client retains the submitted payload after an uncertain network/server response and locks financial inputs until retry. The completion flag is returned by profile, login, and registration responses, so completed setup stays complete across sessions and devices.

## Appearance and language

The onboarding and Profile screens offer light, dark, and system themes, plus Vietnamese and English. Theme defaults to system. Device preferences use `appearance.theme` and `appearance.language` in SharedPreferences, separately from credentials and financial records. Without a device language selection, the account's preferred language supplies the default; Vietnamese is the fallback. The Profile form also retains the account-language preference for use on other devices.

Material widgets, date pickers, and app-owned screen labels use the selected locale. The source-message catalog is `frontend_app/lib/core/localization/translations.dart`; parameter values are substituted once to preserve names and notes literally. User-created wallet names, notes, group names, and category names remain user data. Currency formatting uses the wallet's currency for individual balances/transactions and the account base currency for aggregate displays. Changing language only changes presentation. Amount privacy continues to mask financial values.

Transfer and wallet input use the displayed locale: English `1,234.56`, Vietnamese `1.234,56`. Invalid or ambiguous grouping is rejected. First-wallet setup explicitly accepts ungrouped decimal input with either a comma or period.

## Layout and recoverable failures

Home uses scrollable compact navigation below 840 px, a navigation rail at 840 px, and an expanded rail at 1200 px. Content is capped at 1100 px. Summary rows and financial list tiles stack when space is narrow or text is enlarged; authentication forms cap their width. System text scaling remains enabled.

The authenticated transport bounds the entire HTTP response to 30 seconds. Connection failures, timeouts, server outages, and invalid authentication remain distinct. Only a definitive rejected refresh/session clears credentials. Failed reads show an error with an explicit retry instead of empty datasets or zero totals. Financial writes are not automatically replayed after a connection failure or timeout; check the saved data before resubmitting. Onboarding and group ledger operations provide their own retry guarantees.

Successful wallet, transaction, budget, data-import, and profile mutations publish a shared data-change event. Mounted dashboard, transaction, wallet, budget, and report tabs reload from their APIs without recreating tab state or losing search/period filters. Load generations discard older responses after a newer request.

## Deployment and validation

Apply `backend/prisma/migrations/20261203010000_experience_onboarding/migration.sql` after the previous PostgreSQL migrations, then generate the Prisma client and deploy backend before frontend. The migration marks existing accounts complete and leaves their wallets and balances intact. As noted in the README, the repository's legacy SQLite migration requires an appropriate PostgreSQL baseline; do not reset an existing database to apply this change.

Validation commands:

```sh
cd backend
npx prisma generate
npm run build
npm test -- --runInBand
npm run test:onboarding:integration
cd ../frontend_app
flutter test
flutter analyze
```

The onboarding integration script creates and drops its own local PostgreSQL database, applies the actual new migration, and verifies existing account preservation, authentication, validation, concurrent setup, exact opening balances, repeated submissions, and skip behavior. It uses `ONBOARDING_TEST_DATABASE_URL` or the local configured `DATABASE_URL` only to locate the PostgreSQL server.

Experience widget tests cover live preference changes without losing form input, preference persistence without modifying credentials, error/retry recovery, localized dates and decimal amounts, cross-tab refresh after create/update/delete/transfer, and populated primary screens at 320/840/1280 px with 100%/200% text scaling.
