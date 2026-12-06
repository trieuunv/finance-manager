import { HttpException, Injectable, Logger } from '@nestjs/common';
import { Cron, CronExpression } from '@nestjs/schedule';
import { PrismaService } from '../prisma/prisma.service';

export const runSources = [
  'RECURRING',
  'NOTIFICATIONS',
  'CSV_IMPORT',
  'BACKUP_RESTORE',
] as const;
export type RunSource = (typeof runSources)[number];
export type RunMetrics = {
  processed: number;
  skipped: number;
  failed: number;
  errorCode?:
    | 'INSUFFICIENT_BALANCE'
    | 'RECURRING_EXECUTION_FAILED'
    | 'RECURRING_LOAD_FAILED'
    | 'NOTIFICATION_SYNC_FAILED'
    | 'REQUEST_REJECTED'
    | 'EXECUTION_FAILED';
};

@Injectable()
export class MonitoringService {
  private readonly logger = new Logger(MonitoringService.name);
  constructor(private readonly prisma: PrismaService) {}

  async start(source: RunSource): Promise<string | null> {
    try {
      return (await this.prisma.operationalRun.create({ data: { source } })).id;
    } catch {
      // Observability must never prevent a financial operation or change its result.
      this.logger.warn('Could not persist operational monitoring metadata');
      return null;
    }
  }

  async finish(id: string | null, metrics: RunMetrics) {
    if (!id) return;
    try {
      await this.prisma.operationalRun.update({
        where: { id },
        data: {
          ...metrics,
          status: metrics.failed
            ? metrics.processed
              ? 'PARTIAL'
              : 'FAILED'
            : metrics.skipped && metrics.errorCode
              ? 'PARTIAL'
              : 'SUCCEEDED',
          finishedAt: new Date(),
        },
      });
    } catch {
      this.logger.warn('Could not persist operational monitoring metadata');
    }
  }

  async track<T>(
    source: RunSource,
    task: (metrics: RunMetrics) => Promise<T>,
  ): Promise<T> {
    const id = await this.start(source);
    const metrics: RunMetrics = { processed: 0, skipped: 0, failed: 0 };
    try {
      return await task(metrics);
    } catch (error) {
      metrics.failed++;
      metrics.errorCode =
        error instanceof HttpException && error.getStatus() < 500
          ? 'REQUEST_REJECTED'
          : 'EXECUTION_FAILED';
      throw error;
    } finally {
      await this.finish(id, metrics);
    }
  }

  @Cron(CronExpression.EVERY_DAY_AT_3AM)
  async cleanup() {
    try {
      await this.prisma.operationalRun.deleteMany({
        where: { startedAt: { lt: new Date(Date.now() - 30 * 86400000) } },
      });
    } catch {
      this.logger.warn('Could not expire operational monitoring metadata');
    }
  }
}
