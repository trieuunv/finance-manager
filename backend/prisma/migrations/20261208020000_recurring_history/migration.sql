ALTER TABLE "recurring_transactions"
  ADD COLUMN "name" TEXT NOT NULL DEFAULT 'Giao dịch định kỳ',
  ADD COLUMN "note" TEXT,
  ADD COLUMN "currency" TEXT NOT NULL DEFAULT 'VND',
  ADD COLUMN "timeZone" TEXT NOT NULL DEFAULT 'UTC',
  ADD COLUMN "version" INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN "requestId" TEXT,
  ADD COLUMN "creationFingerprint" TEXT,
  ADD COLUMN "lastAttemptAt" TIMESTAMP(3);
UPDATE "recurring_transactions" r SET "currency" = w."currency"
  FROM "wallets" w WHERE w.id = r."walletId";
CREATE UNIQUE INDEX "recurring_transactions_requestId_key" ON "recurring_transactions"("requestId");
ALTER TABLE "recurring_transactions" DROP CONSTRAINT "recurring_transactions_walletId_fkey";
ALTER TABLE "recurring_transactions" ADD CONSTRAINT "recurring_transactions_walletId_fkey"
  FOREIGN KEY ("walletId") REFERENCES "wallets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;
CREATE TABLE "recurring_executions" (
  "id" TEXT NOT NULL, "recurringTransactionId" TEXT NOT NULL,
  "scheduledFor" TIMESTAMP(3) NOT NULL, "attemptedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "status" TEXT NOT NULL, "source" TEXT NOT NULL, "scheduleVersion" INTEGER NOT NULL, "errorCode" TEXT,
  "amount" DECIMAL(15,2) NOT NULL, "currency" TEXT NOT NULL, "type" "TransactionType" NOT NULL,
  "walletId" TEXT NOT NULL, "walletName" TEXT NOT NULL, "categoryName" TEXT NOT NULL, "note" TEXT,
  "requestId" TEXT, "occurrenceKey" TEXT, "transactionId" TEXT,
  CONSTRAINT "recurring_executions_pkey" PRIMARY KEY ("id"),
  CONSTRAINT "recurring_executions_recurringTransactionId_fkey" FOREIGN KEY ("recurringTransactionId") REFERENCES "recurring_transactions"("id") ON DELETE CASCADE ON UPDATE CASCADE,
  CONSTRAINT "recurring_executions_transactionId_fkey" FOREIGN KEY ("transactionId") REFERENCES "transactions"("id") ON DELETE SET NULL ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "recurring_executions_requestId_key" ON "recurring_executions"("requestId");
CREATE UNIQUE INDEX "recurring_executions_occurrenceKey_key" ON "recurring_executions"("occurrenceKey");
CREATE UNIQUE INDEX "recurring_executions_transactionId_key" ON "recurring_executions"("transactionId");
CREATE INDEX "recurring_executions_recurringTransactionId_attemptedAt_id_idx" ON "recurring_executions"("recurringTransactionId", "attemptedAt", "id");
