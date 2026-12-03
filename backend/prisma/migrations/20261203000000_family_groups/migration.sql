-- CreateTable
CREATE TABLE "family_groups" (
    "id" TEXT NOT NULL,
    "ownerId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "currency" TEXT NOT NULL DEFAULT 'VND',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "family_groups_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_members" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "userId" TEXT,
    "name" TEXT NOT NULL,
    "role" TEXT NOT NULL DEFAULT 'MEMBER',
    "removedAt" TIMESTAMP(3),
    "joinedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_members_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_invitations" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "email" TEXT NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_invitations_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "shared_wallets" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "balance" DECIMAL(15,2) NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "shared_wallets_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_contributions" (
    "id" TEXT NOT NULL,
    "walletId" TEXT NOT NULL,
    "memberId" TEXT NOT NULL,
    "amount" DECIMAL(15,2) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_contributions_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "shared_budgets" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "month" INTEGER NOT NULL,
    "year" INTEGER NOT NULL,
    "limitAmount" DECIMAL(15,2) NOT NULL,

    CONSTRAINT "shared_budgets_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_expenses" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "payerId" TEXT NOT NULL,
    "walletId" TEXT,
    "title" TEXT NOT NULL,
    "amount" DECIMAL(15,2) NOT NULL,
    "expenseDate" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_expenses_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_expense_shares" (
    "expenseId" TEXT NOT NULL,
    "memberId" TEXT NOT NULL,
    "amount" DECIMAL(15,2) NOT NULL,

    CONSTRAINT "group_expense_shares_pkey" PRIMARY KEY ("expenseId","memberId")
);

-- CreateTable
CREATE TABLE "group_settlements" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "fromMemberId" TEXT NOT NULL,
    "toMemberId" TEXT NOT NULL,
    "amount" DECIMAL(15,2) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_settlements_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_activities" (
    "id" TEXT NOT NULL,
    "groupId" TEXT NOT NULL,
    "actorMemberId" TEXT NOT NULL,
    "actorName" TEXT NOT NULL,
    "action" TEXT NOT NULL,
    "resourceId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "group_activities_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "group_mutations" (
    "groupId" TEXT NOT NULL,
    "requestId" TEXT NOT NULL,
    "payloadHash" TEXT NOT NULL,
    "result" JSONB NOT NULL,

    CONSTRAINT "group_mutations_pkey" PRIMARY KEY ("groupId","requestId")
);

-- CreateIndex
CREATE INDEX "family_groups_ownerId_idx" ON "family_groups"("ownerId");

-- CreateIndex
CREATE UNIQUE INDEX "group_members_groupId_userId_key" ON "group_members"("groupId", "userId");

-- CreateIndex
CREATE INDEX "group_invitations_email_expiresAt_idx" ON "group_invitations"("email", "expiresAt");

-- CreateIndex
CREATE UNIQUE INDEX "group_invitations_groupId_email_key" ON "group_invitations"("groupId", "email");

-- CreateIndex
CREATE INDEX "shared_wallets_groupId_idx" ON "shared_wallets"("groupId");

-- CreateIndex
CREATE INDEX "group_contributions_walletId_createdAt_idx" ON "group_contributions"("walletId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "shared_budgets_groupId_month_year_key" ON "shared_budgets"("groupId", "month", "year");

-- CreateIndex
CREATE INDEX "group_expenses_groupId_expenseDate_idx" ON "group_expenses"("groupId", "expenseDate");

-- CreateIndex
CREATE INDEX "group_settlements_groupId_createdAt_idx" ON "group_settlements"("groupId", "createdAt");

-- CreateIndex
CREATE INDEX "group_activities_groupId_createdAt_idx" ON "group_activities"("groupId", "createdAt");

-- AddForeignKey
ALTER TABLE "family_groups" ADD CONSTRAINT "family_groups_ownerId_fkey" FOREIGN KEY ("ownerId") REFERENCES "users"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_members" ADD CONSTRAINT "group_members_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_members" ADD CONSTRAINT "group_members_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE SET NULL ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_invitations" ADD CONSTRAINT "group_invitations_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "shared_wallets" ADD CONSTRAINT "shared_wallets_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_contributions" ADD CONSTRAINT "group_contributions_walletId_fkey" FOREIGN KEY ("walletId") REFERENCES "shared_wallets"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_contributions" ADD CONSTRAINT "group_contributions_memberId_fkey" FOREIGN KEY ("memberId") REFERENCES "group_members"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "shared_budgets" ADD CONSTRAINT "shared_budgets_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_expenses" ADD CONSTRAINT "group_expenses_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_expenses" ADD CONSTRAINT "group_expenses_payerId_fkey" FOREIGN KEY ("payerId") REFERENCES "group_members"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_expenses" ADD CONSTRAINT "group_expenses_walletId_fkey" FOREIGN KEY ("walletId") REFERENCES "shared_wallets"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_expense_shares" ADD CONSTRAINT "group_expense_shares_expenseId_fkey" FOREIGN KEY ("expenseId") REFERENCES "group_expenses"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_expense_shares" ADD CONSTRAINT "group_expense_shares_memberId_fkey" FOREIGN KEY ("memberId") REFERENCES "group_members"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_settlements" ADD CONSTRAINT "group_settlements_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_settlements" ADD CONSTRAINT "group_settlements_fromMemberId_fkey" FOREIGN KEY ("fromMemberId") REFERENCES "group_members"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_settlements" ADD CONSTRAINT "group_settlements_toMemberId_fkey" FOREIGN KEY ("toMemberId") REFERENCES "group_members"("id") ON DELETE RESTRICT ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_activities" ADD CONSTRAINT "group_activities_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "group_mutations" ADD CONSTRAINT "group_mutations_groupId_fkey" FOREIGN KEY ("groupId") REFERENCES "family_groups"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Financial and role invariants also hold for writes outside the HTTP layer.
ALTER TABLE "group_members" ADD CONSTRAINT "group_members_role_check" CHECK ("role" IN ('MEMBER', 'MANAGER'));
ALTER TABLE "shared_wallets" ADD CONSTRAINT "shared_wallets_balance_check" CHECK ("balance" >= 0);
ALTER TABLE "group_contributions" ADD CONSTRAINT "group_contributions_amount_check" CHECK ("amount" > 0);
ALTER TABLE "shared_budgets" ADD CONSTRAINT "shared_budgets_period_check" CHECK ("month" BETWEEN 1 AND 12 AND "year" BETWEEN 2000 AND 9999 AND "limitAmount" > 0);
ALTER TABLE "group_expenses" ADD CONSTRAINT "group_expenses_amount_check" CHECK ("amount" > 0);
ALTER TABLE "group_expense_shares" ADD CONSTRAINT "group_expense_shares_amount_check" CHECK ("amount" > 0);
ALTER TABLE "group_settlements" ADD CONSTRAINT "group_settlements_payment_check" CHECK ("amount" > 0 AND "fromMemberId" <> "toMemberId");
