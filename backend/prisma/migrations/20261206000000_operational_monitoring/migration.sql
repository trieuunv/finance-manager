CREATE TABLE "operational_runs" (
    "id" TEXT NOT NULL,
    "source" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'RUNNING',
    "startedAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "finishedAt" TIMESTAMP(3),
    "processed" INTEGER NOT NULL DEFAULT 0,
    "skipped" INTEGER NOT NULL DEFAULT 0,
    "failed" INTEGER NOT NULL DEFAULT 0,
    "errorCode" TEXT,
    CONSTRAINT "operational_runs_pkey" PRIMARY KEY ("id")
);
CREATE INDEX "operational_runs_source_startedAt_idx" ON "operational_runs"("source", "startedAt");
CREATE INDEX "operational_runs_status_startedAt_idx" ON "operational_runs"("status", "startedAt");
CREATE INDEX "operational_runs_startedAt_idx" ON "operational_runs"("startedAt");
