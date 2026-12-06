import { Injectable } from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import {
  MonitoringQueryDto,
  PageDto,
  RecurringMonitorQueryDto,
} from './dto/admin.dto';

const jobDefinitions = [
  { source: 'RECURRING', intervalSeconds: 3600, staleAfterSeconds: 7200 },
  { source: 'NOTIFICATIONS', intervalSeconds: 60, staleAfterSeconds: 300 },
];

@Injectable()
export class AdminMonitoringService {
  constructor(private readonly prisma: PrismaService) {}

  private since(days: number, now: Date) {
    return new Date(now.getTime() - days * 86400000);
  }

  private deliveryWhere(
    days: number,
    now: Date,
  ): Prisma.NotificationDeliveryWhereInput {
    return {
      event: {
        cancelledAt: null,
        scheduledFor: { gte: this.since(days, now), lte: now },
      },
      OR: [
        { status: { in: ['UNKNOWN', 'RETRY', 'EXPIRED', 'UNCONFIGURED'] } },
        { status: 'PENDING', attempts: { gt: 0 } },
        {
          status: 'SENDING',
          attemptedAt: { lt: new Date(now.getTime() - 300000) },
        },
      ],
    };
  }

  async summary(query: MonitoringQueryDto, now = new Date()) {
    return this.prisma.$transaction(
      async (tx) => {
        const [
          runs,
          recurringDue,
          recurringActive,
          recurringPaused,
          deliveryAttention,
          jobs,
        ] = await Promise.all([
          tx.operationalRun.groupBy({
            by: ['status'],
            where: {
              startedAt: { gte: this.since(query.days, now), lte: now },
            },
            _count: { _all: true },
          }),
          tx.recurringTransaction.count({
            where: { isActive: true, nextExecutionDate: { lte: now } },
          }),
          tx.recurringTransaction.count({ where: { isActive: true } }),
          tx.recurringTransaction.count({ where: { isActive: false } }),
          tx.notificationDelivery.count({
            where: this.deliveryWhere(query.days, now),
          }),
          Promise.all(
            jobDefinitions.map(async (definition) => {
              const latestRun = await tx.operationalRun.findFirst({
                where: { source: definition.source, startedAt: { lte: now } },
                orderBy: [{ startedAt: 'desc' }, { id: 'desc' }],
              });
              const stale =
                latestRun &&
                now.getTime() - latestRun.startedAt.getTime() >
                  definition.staleAfterSeconds * 1000;
              return {
                ...definition,
                health: !latestRun
                  ? 'UNOBSERVED'
                  : stale
                    ? 'STALE'
                    : latestRun.status === 'RUNNING'
                      ? 'RUNNING'
                      : latestRun.status === 'SUCCEEDED'
                        ? 'HEALTHY'
                        : 'ATTENTION',
                latestRun,
              };
            }),
          ),
        ]);
        return {
          success: true,
          data: {
            generatedAt: now,
            days: query.days,
            retentionDays: 30,
            runs: Object.fromEntries(
              runs.map((row) => [row.status, row._count._all]),
            ),
            recurring: {
              due: recurringDue,
              active: recurringActive,
              paused: recurringPaused,
            },
            deliveryAttention,
            jobs,
          },
        };
      },
      { isolationLevel: 'RepeatableRead' },
    );
  }

  async runs(query: MonitoringQueryDto, now = new Date()) {
    const where: Prisma.OperationalRunWhereInput = {
      startedAt: { gte: this.since(query.days, now), lte: now },
      AND: [
        ...(query.kind
          ? [
              {
                source: {
                  in:
                    query.kind === 'jobs'
                      ? ['RECURRING', 'NOTIFICATIONS']
                      : ['NOTIFICATIONS', 'CSV_IMPORT', 'BACKUP_RESTORE'],
                },
              },
            ]
          : []),
        ...(query.source ? [{ source: query.source }] : []),
        ...(query.status ? [{ status: query.status }] : []),
        ...(query.attention === 'true'
          ? [{ status: { in: ['PARTIAL', 'FAILED'] } }]
          : []),
      ],
    };
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.operationalRun.findMany({
          where,
          orderBy: [{ startedAt: 'desc' }, { id: 'desc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.operationalRun.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(data, total, query);
  }

  async recurring(query: RecurringMonitorQueryDto, now = new Date()) {
    const where: Prisma.RecurringTransactionWhereInput = {
      ...(query.state ? { isActive: query.state !== 'paused' } : {}),
      ...(query.state === 'due' ? { nextExecutionDate: { lte: now } } : {}),
    };
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.recurringTransaction.findMany({
          where,
          select: {
            id: true,
            frequency: true,
            isActive: true,
            nextExecutionDate: true,
            startDate: true,
            endDate: true,
          },
          orderBy: [{ nextExecutionDate: 'asc' }, { id: 'asc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.recurringTransaction.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(
      data.map((row) => ({
        ...row,
        isDue: row.isActive && row.nextExecutionDate <= now,
      })),
      total,
      query,
    );
  }

  async deliveries(query: MonitoringQueryDto, now = new Date()) {
    const where = this.deliveryWhere(query.days, now);
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.notificationDelivery.findMany({
          where,
          select: {
            id: true,
            status: true,
            attempts: true,
            attemptedAt: true,
            nextAttemptAt: true,
            event: { select: { category: true, scheduledFor: true } },
          },
          orderBy: [{ event: { scheduledFor: 'desc' } }, { id: 'desc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.notificationDelivery.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(data, total, query);
  }

  private page<T>(data: T[], total: number, query: PageDto) {
    return {
      success: true,
      data,
      meta: {
        total,
        page: query.page,
        limit: query.limit,
        totalPages: Math.ceil(total / query.limit),
      },
    };
  }
}
