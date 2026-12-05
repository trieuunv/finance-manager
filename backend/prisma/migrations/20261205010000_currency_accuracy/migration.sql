ALTER TABLE "transactions"
  ADD COLUMN "transferFee" DECIMAL(15,2) NOT NULL DEFAULT 0,
  ADD COLUMN "exchangeRate" DECIMAL(24,12),
  ADD COLUMN "exchangeRateEffectiveDate" TIMESTAMP(3),
  ADD COLUMN "transferRequestId" TEXT;

CREATE UNIQUE INDEX "transactions_transferRequestId_key"
  ON "transactions"("transferRequestId");

ALTER TABLE "budgets"
  ADD COLUMN "currency" TEXT NOT NULL DEFAULT 'VND';

UPDATE "budgets" AS b
SET "currency" = u."baseCurrency"
FROM "users" AS u
WHERE b."userId" = u."id";
