-- Existing goals were denominated in VND by the original savings API.
ALTER TABLE "savings_goals" ADD COLUMN "currency" TEXT NOT NULL DEFAULT 'VND';
-- Nullable for historical contributions; all new deposits require an idempotency key.
ALTER TABLE "savings_goal_contributions" ADD COLUMN "requestId" TEXT;
CREATE UNIQUE INDEX "savings_goal_contributions_requestId_key" ON "savings_goal_contributions"("requestId");
CREATE INDEX "savings_goal_contributions_savingsGoalId_contributionDate_id_idx"
  ON "savings_goal_contributions"("savingsGoalId", "contributionDate", "id");
