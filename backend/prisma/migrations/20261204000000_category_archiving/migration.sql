ALTER TABLE "categories" ADD COLUMN "isArchived" BOOLEAN NOT NULL DEFAULT false;

CREATE INDEX "categories_userId_isArchived_idx" ON "categories"("userId", "isArchived");
