ALTER TABLE "users" ADD COLUMN "onboardingCompleted" BOOLEAN NOT NULL DEFAULT false;
-- Existing accounts keep their wallets, balances, and established workflow.
UPDATE "users" SET "onboardingCompleted" = true;
