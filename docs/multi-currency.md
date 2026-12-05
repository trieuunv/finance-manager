# Multiple currency rules

This project stores each wallet balance and transaction in the currency of the wallet that owns the amount. Amounts from different currencies must never be added directly.

## Conversion rates

Exchange rates are time series keyed by source currency, destination currency, and effective date. For a transaction dated `D`, the application uses the newest rate whose effective date is on or before `D`. It tries a direct rate, then the inverse rate, then a cross rate through VND. No future rate is used for a historical transaction. The effective date used by a transfer quote is saved with the transfer.

## Totals and reports

- Net worth converts each included wallet balance to the user's current base currency using the latest available rates.
- Reports convert income and expenses to the current base currency using the historical rate for each transaction's date. Transfers are excluded from income and expense totals.
- A budget stores the user's base currency when the budget is first created. Later changes to the user's base currency do not change the meaning of that budget limit. Expenses are converted to that stored currency using each expense date's rate.
- If a required conversion is unavailable, the affected total is incomplete. The API returns `isComplete: false` and `missingRates`; summary amounts are `null`, and the client shows a warning instead of presenting a partial result as complete.

## Wallets and transfers

A wallet currency may be changed only while the wallet has no transactions. Once transaction history exists, create another wallet so historical amounts keep their original meaning. When changing currency on an empty wallet, an explicitly supplied opening balance is interpreted in the new currency; otherwise the existing balance is converted using the current rate.

A transfer records the source amount, source-currency fee, converted destination amount, rate, and rate effective date. Both wallet balance changes and the transfer record are written in one database transaction. `requestId` makes retries idempotent. Editing a transfer reverses the old debit and credit and applies the updated values atomically; deleting it reverses the saved source amount plus fee and the saved destination amount.

## Rounding

VND and JPY amounts are rounded to whole units. The other supported currencies (USD, EUR, GBP, SGD, AUD, CAD) use two fractional digits. Reports and budget spending sum converted amounts before rounding the final total; individual transfers round the credited amount to the destination currency precision.
