import {
  BadRequestException,
  ConflictException,
  HttpException,
  Injectable,
  Logger,
  NotFoundException,
} from '@nestjs/common';
import { Cron, CronExpression } from '@nestjs/schedule';
import {
  Prisma,
  RecurringTransaction,
  RecurringExecution,
} from '@prisma/client';
import { createHash } from 'node:crypto';
import { PrismaService } from '../prisma/prisma.service';
import {
  MonitoringService,
  RunMetrics,
} from '../monitoring/monitoring.service';
import { roundCurrency } from '../common/utils/currencies';
import { CreateRecurringTransactionDto } from './dto/create-recurring-transaction.dto';
import { UpdateRecurringTransactionDto } from './dto/update-recurring-transaction.dto';
import { ExecuteRecurringTransactionDto } from './dto/execute-recurring-transaction.dto';
import { nextOccurrence, validRecurringZone } from './recurring-time';

const relations = {
  wallet: { select: { id: true, name: true, currency: true } },
  category: { select: { id: true, name: true, type: true, isArchived: true } },
  _count: { select: { executions: true } },
};
const historyOrder = [
  { attemptedAt: 'desc' as const },
  { id: 'desc' as const },
];

@Injectable()
export class RecurringTransactionsService {
  private readonly logger = new Logger(RecurringTransactionsService.name);
  private processing = false;
  constructor(
    private readonly prisma: PrismaService,
    private readonly monitoring: MonitoringService,
  ) {}

  private serialize(row: RecurringTransaction) {
    return {
      ...row,
      amount: Number(row.amount),
      status:
        row.endDate && row.nextExecutionDate > row.endDate
          ? 'FINISHED'
          : row.isActive
            ? 'ACTIVE'
            : 'PAUSED',
    };
  }
  private execution(row: RecurringExecution) {
    return { ...row, amount: Number(row.amount) };
  }
  private async lock(
    tx: Prisma.TransactionClient,
    id: string,
    userId?: string,
  ) {
    const rows =
      userId === undefined
        ? await tx.$queryRaw<
            RecurringTransaction[]
          >`SELECT * FROM recurring_transactions WHERE id = ${id} FOR UPDATE`
        : await tx.$queryRaw<
            RecurringTransaction[]
          >`SELECT * FROM recurring_transactions WHERE id = ${id} AND "userId" = ${userId} FOR UPDATE`;
    if (!rows.length)
      throw new NotFoundException('Lịch giao dịch không tồn tại');
    return rows[0];
  }
  private amount(amount: number, currency: string) {
    if (
      !Number.isFinite(amount) ||
      amount <= 0 ||
      amount > 999999999999 ||
      roundCurrency(amount, currency) !== amount
    )
      throw new BadRequestException(
        'Số tiền không hợp lệ theo tiền tệ của lịch',
      );
  }
  private dates(start: Date, end: Date | null, zone: string) {
    if (!validRecurringZone(zone))
      throw new BadRequestException('Múi giờ IANA không hợp lệ');
    if (end && end < start)
      throw new BadRequestException('Ngày kết thúc phải từ ngày bắt đầu');
  }
  private async references(
    tx: Prisma.TransactionClient,
    userId: string,
    walletId: string,
    categoryId: string,
    type: string,
    currency?: string,
  ) {
    // Currency edits also lock the wallet before checking schedule references.
    await tx.$queryRaw`SELECT id FROM wallets WHERE id = ${walletId} AND "userId" = ${userId} FOR UPDATE`;
    const wallet = await tx.wallet.findFirst({
      where: { id: walletId, userId },
    });
    if (!wallet) throw new NotFoundException('Ví không tồn tại');
    if (currency && wallet.currency !== currency)
      throw new BadRequestException('Ví phải cùng tiền tệ với lịch');
    const category = await tx.category.findFirst({
      where: {
        id: categoryId,
        OR: [{ userId }, { userId: null }],
        type: type as any,
        isArchived: false,
      },
    });
    if (!category)
      throw new BadRequestException(
        'Danh mục phải còn hoạt động, thuộc tài khoản và cùng loại thu/chi',
      );
    return { wallet, category };
  }

  async findAll(userId: string) {
    const rows = await this.prisma.recurringTransaction.findMany({
      where: { userId },
      include: relations,
      orderBy: [{ nextExecutionDate: 'asc' }, { id: 'asc' }],
    });
    return {
      success: true,
      data: rows.map((row) => ({
        ...this.serialize(row),
        executionCount: row._count.executions,
      })),
    };
  }
  async findOne(userId: string, id: string) {
    const row = await this.prisma.recurringTransaction.findFirst({
      where: { id, userId },
      include: relations,
    });
    if (!row) throw new NotFoundException('Lịch giao dịch không tồn tại');
    return {
      success: true,
      data: { ...this.serialize(row), executionCount: row._count.executions },
    };
  }
  async history(userId: string, id: string, cursor?: string) {
    await this.findOne(userId, id);
    if (
      cursor !== undefined &&
      (typeof cursor !== 'string' || !cursor || cursor.length > 100)
    ) {
      throw new BadRequestException('Mốc lịch sử không hợp lệ');
    }
    let before: RecurringExecution | null = null;
    if (cursor) {
      before = await this.prisma.recurringExecution.findFirst({
        where: { id: cursor, recurringTransactionId: id },
      });
      if (!before) throw new BadRequestException('Mốc lịch sử không hợp lệ');
    }
    const rows = await this.prisma.recurringExecution.findMany({
      where: {
        recurringTransactionId: id,
        ...(before
          ? {
              OR: [
                { attemptedAt: { lt: before.attemptedAt } },
                { attemptedAt: before.attemptedAt, id: { lt: before.id } },
              ],
            }
          : {}),
      },
      orderBy: historyOrder,
      take: 31,
    });
    return {
      success: true,
      data: rows.slice(0, 30).map((row) => this.execution(row)),
      nextCursor: rows.length > 30 ? rows[29].id : null,
    };
  }
  async create(userId: string, dto: CreateRecurringTransactionDto) {
    const startDate = new Date(dto.startDate),
      endDate = dto.endDate ? new Date(dto.endDate) : null;
    const timeZone = dto.timeZone ?? 'UTC',
      frequency = dto.frequency ?? 'MONTHLY';
    this.dates(startDate, endDate, timeZone);
    const fingerprint = createHash('sha256')
      .update(
        JSON.stringify([
          userId,
          dto.walletId,
          dto.categoryId,
          dto.amount,
          dto.type,
          frequency,
          startDate.toISOString(),
          endDate?.toISOString() ?? null,
          timeZone,
          dto.name ?? null,
          dto.note ?? '',
        ]),
      )
      .digest('hex');
    try {
      return await this.prisma.$transaction(async (tx) => {
        await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${`recurring-create:${userId}:${dto.requestId}`}))`;
        await tx.$queryRaw`SELECT id FROM users WHERE id = ${userId} FOR KEY SHARE`;
        const previous = await tx.recurringTransaction.findUnique({
          where: { requestId: dto.requestId },
        });
        if (previous) {
          if (
            previous.userId !== userId ||
            previous.creationFingerprint !== fingerprint
          )
            throw new ConflictException(
              'Mã yêu cầu đã được dùng cho lịch khác',
            );
          return {
            success: true,
            data: this.serialize(previous),
            replayed: true,
          };
        }
        const { wallet, category } = await this.references(
          tx,
          userId,
          dto.walletId,
          dto.categoryId,
          dto.type,
        );
        this.amount(dto.amount, wallet.currency);
        const row = await tx.recurringTransaction.create({
          data: {
            userId,
            walletId: dto.walletId,
            categoryId: dto.categoryId,
            amount: dto.amount,
            type: dto.type,
            frequency,
            startDate,
            endDate,
            timeZone,
            currency: wallet.currency,
            name: dto.name ?? category.name,
            note: dto.note || null,
            nextExecutionDate: startDate,
            requestId: dto.requestId,
            creationFingerprint: fingerprint,
          },
        });
        return { success: true, data: this.serialize(row) };
      });
    } catch (error) {
      if ((error as any)?.code === 'P2002')
        throw new ConflictException('Mã yêu cầu đã được dùng cho lịch khác');
      throw error;
    }
  }
  async update(userId: string, id: string, dto: UpdateRecurringTransactionDto) {
    return this.prisma.$transaction(async (tx) => {
      const row = await this.lock(tx, id, userId);
      if (row.version !== dto.version)
        throw new ConflictException(
          'Lịch vừa thay đổi; hãy làm mới trước khi chỉnh sửa',
        );
      const startDate = dto.startDate ? new Date(dto.startDate) : row.startDate;
      const endDate =
        dto.endDate === undefined
          ? row.endDate
          : dto.endDate === null
            ? null
            : new Date(dto.endDate);
      const timeZone = dto.timeZone ?? row.timeZone,
        frequency = dto.frequency ?? row.frequency;
      this.dates(startDate, endDate, timeZone);
      // Pausing and fixing a broken reference must remain possible.
      const financialEdit = ['walletId', 'categoryId', 'amount', 'type'].some(
        (key) => dto[key] !== undefined,
      );
      if (financialEdit || dto.isActive === true)
        await this.references(
          tx,
          userId,
          dto.walletId ?? row.walletId,
          dto.categoryId ?? row.categoryId,
          dto.type ?? row.type,
          row.currency,
        );
      this.amount(dto.amount ?? Number(row.amount), row.currency);
      const changed =
        startDate.getTime() !== row.startDate.getTime() ||
        frequency !== row.frequency ||
        timeZone !== row.timeZone;
      const nextExecutionDate = changed
        ? nextOccurrence(startDate, frequency, new Date(), timeZone)
        : row.nextExecutionDate;
      const active = dto.isActive ?? row.isActive;
      if (dto.isActive === true && endDate && nextExecutionDate > endDate)
        throw new BadRequestException(
          'Lịch đã kết thúc; hãy điều chỉnh ngày kết thúc',
        );
      const updated = await tx.recurringTransaction.update({
        where: { id },
        data: {
          name: dto.name,
          note: dto.note,
          walletId: dto.walletId,
          categoryId: dto.categoryId,
          amount: dto.amount,
          type: dto.type,
          frequency,
          startDate,
          endDate,
          timeZone,
          nextExecutionDate,
          isActive: endDate && nextExecutionDate > endDate ? false : active,
          version: { increment: 1 },
        },
      });
      return { success: true, data: this.serialize(updated) };
    });
  }
  async remove(userId: string, id: string) {
    return this.prisma.$transaction(async (tx) => {
      await this.lock(tx, id, userId);
      if (
        await tx.recurringExecution.count({
          where: { recurringTransactionId: id },
        })
      )
        throw new BadRequestException(
          'Lịch đã có lịch sử; hãy tạm dừng để giữ lịch sử',
        );
      await tx.recurringTransaction.delete({ where: { id } });
      return { success: true };
    });
  }

  private async attempt(
    id: string,
    scheduledFor: Date,
    now: Date,
    source: 'MANUAL' | 'AUTOMATIC',
    userId?: string,
    requestId?: string,
    version?: number,
  ) {
    return this.prisma.$transaction(async (tx) => {
      const owner =
        userId ??
        (
          await tx.recurringTransaction.findUnique({
            where: { id },
            select: { userId: true },
          })
        )?.userId;
      if (!owner) throw new NotFoundException('Lịch giao dịch không tồn tại');
      // Acquire the user FK lock before the schedule/wallet locks. Creation and
      // account operations also lock users first, avoiding an inverse lock order.
      await tx.$queryRaw`SELECT id FROM users WHERE id = ${owner} FOR KEY SHARE`;
      const row = await this.lock(tx, id, owner);
      if (requestId) {
        const prior = await tx.recurringExecution.findUnique({
          where: { requestId },
        });
        if (prior) {
          if (
            prior.recurringTransactionId !== id ||
            prior.scheduledFor.getTime() !== scheduledFor.getTime() ||
            prior.scheduleVersion !== version
          )
            throw new ConflictException(
              'Mã yêu cầu đã được dùng cho lần thực thi khác',
            );
          return {
            execution: this.execution(prior),
            schedule: this.serialize(row),
            replayed: true,
          };
        }
      }
      if (
        source === 'MANUAL' &&
        (row.version !== version ||
          row.nextExecutionDate.getTime() !== scheduledFor.getTime())
      )
        throw new ConflictException(
          'Lịch vừa thay đổi; hãy làm mới trước khi thực thi',
        );
      if (
        !row.isActive ||
        row.nextExecutionDate.getTime() !== scheduledFor.getTime()
      )
        return null;
      if (row.endDate && scheduledFor > row.endDate) {
        await tx.recurringTransaction.update({
          where: { id },
          data: { isActive: false, version: { increment: 1 } },
        });
        return null;
      }
      if (scheduledFor > now)
        throw new BadRequestException('Kỳ thực thi chưa đến hạn');
      if (source === 'AUTOMATIC') {
        const failure = await tx.recurringExecution.findFirst({
          where: { recurringTransactionId: id, scheduledFor, status: 'FAILED' },
          orderBy: historyOrder,
        });
        if (
          failure &&
          now.getTime() - failure.attemptedAt.getTime() < 15 * 60000
        )
          return null;
      }
      const wallet = await tx.wallet.findFirst({
        where: { id: row.walletId, userId: row.userId },
      });
      const category = await tx.category.findFirst({
        where: {
          id: row.categoryId,
          OR: [{ userId: row.userId }, { userId: null }],
          isArchived: false,
          type: row.type,
        },
      });
      const user = await tx.user.findUnique({
        where: { id: row.userId },
        select: { status: true },
      });
      let errorCode = !wallet
        ? 'WALLET_NOT_FOUND'
        : wallet.currency !== row.currency
          ? 'WALLET_CURRENCY_CHANGED'
          : !category
            ? 'INVALID_CATEGORY'
            : user?.status !== 'ACTIVE'
              ? 'ACCOUNT_INACTIVE'
              : !['EXPENSE', 'INCOME'].includes(row.type) ||
                  Number(row.amount) <= 0 ||
                  roundCurrency(Number(row.amount), row.currency) !==
                    Number(row.amount)
                ? 'INVALID_AMOUNT'
                : null;
      if (!errorCode) {
        const changed = await tx.wallet.updateMany({
          where: {
            id: row.walletId,
            userId: row.userId,
            currency: row.currency,
            balance:
              row.type === 'EXPENSE'
                ? { gte: row.amount }
                : {
                    lte: new Prisma.Decimal('9999999999999.99').minus(
                      row.amount,
                    ),
                  },
          },
          data: {
            balance:
              row.type === 'EXPENSE'
                ? { decrement: row.amount }
                : { increment: row.amount },
          },
        });
        if (changed.count !== 1)
          errorCode =
            row.type === 'EXPENSE' ? 'INSUFFICIENT_BALANCE' : 'BALANCE_LIMIT';
      }
      const transaction = errorCode
        ? null
        : await tx.transaction.create({
            data: {
              userId: row.userId,
              walletId: row.walletId,
              categoryId: row.categoryId,
              amount: row.amount,
              type: row.type,
              transactionDate: scheduledFor,
              note: row.note ?? `[Định kỳ] ${row.name}`,
            },
          });
      const execution = await tx.recurringExecution.create({
        data: {
          recurringTransactionId: id,
          scheduledFor,
          attemptedAt: now,
          status: errorCode ? 'FAILED' : 'SUCCEEDED',
          source,
          errorCode,
          scheduleVersion: row.version,
          amount: row.amount,
          currency: row.currency,
          type: row.type,
          walletId: row.walletId,
          walletName: wallet?.name ?? '',
          categoryName: category?.name ?? '',
          note: row.note,
          requestId,
          transactionId: transaction?.id,
          occurrenceKey: transaction
            ? `${id}:${scheduledFor.toISOString()}`
            : null,
        },
      });
      const next = errorCode
        ? row.nextExecutionDate
        : nextOccurrence(
            row.startDate,
            row.frequency,
            scheduledFor,
            row.timeZone,
          );
      const updated = await tx.recurringTransaction.update({
        where: { id },
        data: {
          lastAttemptAt: now,
          nextExecutionDate: next,
          isActive: row.endDate && next > row.endDate ? false : row.isActive,
          version: transaction ? { increment: 1 } : undefined,
        },
      });
      return {
        execution: this.execution(execution),
        schedule: this.serialize(updated),
        replayed: false,
      };
    });
  }

  @Cron(CronExpression.EVERY_MINUTE)
  async processDue(now: Date = new Date()) {
    if (this.processing) return { executed: 0, skipped: 0 };
    this.processing = true;
    let executed = 0,
      skipped = 0;
    const metrics: RunMetrics = { processed: 0, skipped: 0, failed: 0 };
    let runId: string | null = null;
    try {
      runId = await this.monitoring.start('RECURRING');
      const due = await this.prisma.recurringTransaction.findMany({
        where: {
          isActive: true,
          nextExecutionDate: { lte: now },
          user: { status: 'ACTIVE' },
        },
        orderBy: [
          { lastAttemptAt: { sort: 'asc', nulls: 'first' } },
          { nextExecutionDate: 'asc' },
          { id: 'asc' },
        ],
        take: 200,
      });
      for (const row of due) {
        let scheduledFor = row.nextExecutionDate;
        for (let i = 0; i < 31 && scheduledFor <= now; i++) {
          try {
            const result = await this.attempt(
              row.id,
              scheduledFor,
              now,
              'AUTOMATIC',
            );
            if (!result) break;
            if (result.execution.status === 'FAILED') {
              skipped++;
              metrics.errorCode ??=
                result.execution.errorCode === 'INSUFFICIENT_BALANCE'
                  ? 'INSUFFICIENT_BALANCE'
                  : 'RECURRING_EXECUTION_FAILED';
              break;
            }
            executed++;
            if (!result.schedule.isActive) break;
            scheduledFor = result.schedule.nextExecutionDate;
          } catch (error) {
            await this.recordFailure(row.id, scheduledFor, now, 'AUTOMATIC');
            metrics.failed++;
            metrics.errorCode = 'RECURRING_EXECUTION_FAILED';
            this.logger.error(`Thực thi lịch ${row.id} thất bại`, error);
            break;
          }
        }
      }
    } catch (error) {
      metrics.failed++;
      metrics.errorCode = 'RECURRING_LOAD_FAILED';
      this.logger.error('Không tải được lịch đến hạn', error);
    } finally {
      metrics.processed = executed;
      metrics.skipped = skipped;
      try {
        await this.monitoring.finish(runId, metrics);
      } finally {
        this.processing = false;
      }
    }
    return { executed, skipped };
  }
  async executeNow(
    userId: string,
    id: string,
    dto: ExecuteRecurringTransactionDto,
  ) {
    try {
      const result = await this.attempt(
        id,
        new Date(dto.scheduledFor),
        new Date(),
        'MANUAL',
        userId,
        dto.requestId,
        dto.version,
      );
      if (!result)
        throw new BadRequestException('Lịch đang tạm dừng hoặc đã kết thúc');
      return { success: true, data: result };
    } catch (error) {
      if ((error as any)?.code === 'P2002')
        throw new ConflictException(
          'Mã yêu cầu đã được dùng cho lần thực thi khác',
        );
      if (error instanceof HttpException) throw error;
      await this.recordFailure(
        id,
        new Date(dto.scheduledFor),
        new Date(),
        'MANUAL',
        userId,
        dto.requestId,
        dto.version,
      );
      throw error;
    }
  }

  // A failed booking transaction is rolled back before its diagnostic history is
  // written. A second lock prevents attributing it to an occurrence another worker
  // has already completed. Database outages can also prevent this best-effort write.
  private async recordFailure(
    id: string,
    scheduledFor: Date,
    now: Date,
    source: string,
    userId?: string,
    requestId?: string,
    version?: number,
  ) {
    try {
      await this.prisma.$transaction(async (tx) => {
        const row = await this.lock(tx, id, userId);
        if (
          row.nextExecutionDate.getTime() !== scheduledFor.getTime() ||
          (version !== undefined && version !== row.version)
        )
          return;
        if (
          requestId &&
          (await tx.recurringExecution.findUnique({ where: { requestId } }))
        )
          return;
        const wallet = await tx.wallet.findUnique({
            where: { id: row.walletId },
          }),
          category = await tx.category.findUnique({
            where: { id: row.categoryId },
          });
        await tx.recurringExecution.create({
          data: {
            recurringTransactionId: id,
            scheduledFor,
            attemptedAt: now,
            status: 'FAILED',
            source,
            errorCode: 'EXECUTION_FAILED',
            scheduleVersion: row.version,
            amount: row.amount,
            currency: row.currency,
            type: row.type,
            walletId: row.walletId,
            walletName: wallet?.name ?? '',
            categoryName: category?.name ?? '',
            note: row.note,
            requestId,
          },
        });
        await tx.recurringTransaction.update({
          where: { id },
          data: { lastAttemptAt: now },
        });
      });
    } catch {
      this.logger.warn('Không thể lưu lịch sử lần thực thi thất bại');
    }
  }
}
