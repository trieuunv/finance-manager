-- Keep the transaction source for split bills and settlements explicit so
-- transaction editing cannot silently desynchronize their ledgers.
ALTER TABLE "split_bills"
  ADD COLUMN "transactionId" TEXT;

ALTER TABLE "transactions"
  ADD COLUMN "splitShareId" TEXT;

CREATE UNIQUE INDEX "split_bills_transactionId_key"
  ON "split_bills"("transactionId");

CREATE INDEX "transactions_splitShareId_idx"
  ON "transactions"("splitShareId");

ALTER TABLE "split_bills"
  ADD CONSTRAINT "split_bills_transactionId_fkey"
  FOREIGN KEY ("transactionId") REFERENCES "transactions"("id")
  ON DELETE SET NULL ON UPDATE CASCADE;

ALTER TABLE "transactions"
  ADD CONSTRAINT "transactions_splitShareId_fkey"
  FOREIGN KEY ("splitShareId") REFERENCES "split_shares"("id")
  ON DELETE SET NULL ON UPDATE CASCADE;
