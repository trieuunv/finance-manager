CREATE TABLE "service_requests" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "clientRequestId" TEXT NOT NULL,
    "type" TEXT NOT NULL,
    "subject" VARCHAR(150) NOT NULL,
    "description" VARCHAR(5000) NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'OPEN',
    "response" VARCHAR(5000),
    "assignedToId" TEXT,
    "version" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    "closedAt" TIMESTAMP(3),
    CONSTRAINT "service_requests_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "service_requests_type_check" CHECK ("type" IN ('SUPPORT', 'DATA_EXPORT', 'ACCOUNT_DELETION')),
    CONSTRAINT "service_requests_status_check" CHECK ("status" IN ('OPEN', 'IN_PROGRESS', 'RESOLVED', 'REJECTED')),
    CONSTRAINT "service_requests_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE
);
CREATE UNIQUE INDEX "service_requests_userId_clientRequestId_key" ON "service_requests"("userId", "clientRequestId");
CREATE INDEX "service_requests_userId_createdAt_idx" ON "service_requests"("userId", "createdAt");
CREATE INDEX "service_requests_status_type_createdAt_idx" ON "service_requests"("status", "type", "createdAt");
CREATE INDEX "service_requests_assignedToId_createdAt_idx" ON "service_requests"("assignedToId", "createdAt");
