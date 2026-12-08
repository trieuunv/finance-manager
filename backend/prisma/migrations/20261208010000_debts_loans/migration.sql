-- Legacy records retain VND, the denomination of the original debts API.
ALTER TABLE "debts_loans" ADD COLUMN "currency" TEXT NOT NULL DEFAULT 'VND',
  ADD COLUMN "requestId" TEXT, ADD COLUMN "initialWalletId" TEXT,
  ADD COLUMN "creationFingerprint" TEXT,
  ADD COLUMN "isTrackingOnly" BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE "debt_payments" ADD COLUMN "requestId" TEXT,
  ADD COLUMN "requestFingerprint" TEXT;
CREATE UNIQUE INDEX "debts_loans_requestId_key" ON "debts_loans"("requestId");
CREATE UNIQUE INDEX "debt_payments_requestId_key" ON "debt_payments"("requestId");
CREATE INDEX "debt_payments_debtLoanId_paymentDate_id_idx" ON "debt_payments"("debtLoanId", "paymentDate", "id");
ALTER TABLE "debts_loans" ADD CONSTRAINT "debts_loans_initialWalletId_fkey"
  FOREIGN KEY ("initialWalletId") REFERENCES "wallets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
