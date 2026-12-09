-- AlterTable
ALTER TABLE "transactions" ADD COLUMN IF NOT EXISTS "destinationAmount" DECIMAL(15,2);

-- CreateTable
CREATE TABLE IF NOT EXISTS "split_bills" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "walletId" TEXT,
    "title" TEXT NOT NULL,
    "totalAmount" DECIMAL(15,2) NOT NULL,
    "myShare" DECIMAL(15,2) NOT NULL DEFAULT 0.0,
    "billDate" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "note" TEXT,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "split_bills_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE IF NOT EXISTS "split_shares" (
    "id" TEXT NOT NULL,
    "splitBillId" TEXT NOT NULL,
    "participantName" TEXT NOT NULL,
    "amount" DECIMAL(15,2) NOT NULL,
    "paidAmount" DECIMAL(15,2) NOT NULL DEFAULT 0.0,
    "settledAt" TIMESTAMP(3),

    CONSTRAINT "split_shares_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX IF NOT EXISTS "split_bills_userId_billDate_idx" ON "split_bills"("userId", "billDate" DESC);

-- CreateIndex
CREATE INDEX IF NOT EXISTS "split_shares_splitBillId_idx" ON "split_shares"("splitBillId");

-- AddForeignKey
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'split_bills_userId_fkey') THEN
        ALTER TABLE "split_bills" ADD CONSTRAINT "split_bills_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'split_bills_walletId_fkey') THEN
        ALTER TABLE "split_bills" ADD CONSTRAINT "split_bills_walletId_fkey" FOREIGN KEY ("walletId") REFERENCES "wallets"("id") ON DELETE SET NULL ON UPDATE CASCADE;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'split_shares_splitBillId_fkey') THEN
        ALTER TABLE "split_shares" ADD CONSTRAINT "split_shares_splitBillId_fkey" FOREIGN KEY ("splitBillId") REFERENCES "split_bills"("id") ON DELETE CASCADE ON UPDATE CASCADE;
    END IF;
END $$;
