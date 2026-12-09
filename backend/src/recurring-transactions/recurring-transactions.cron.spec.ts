import { Prisma } from '@prisma/client';
import { RecurringTransactionsService } from './recurring-transactions.service';
import { nextOccurrence } from './recurring-time';
const day = (s: string) => new Date(`${s}T00:00:00Z`);

function setup(balance = 1000, endDate: Date | null = null) {
  const row: any = {
    id: 'r1',
    userId: 'u1',
    walletId: 'w1',
    categoryId: 'c1',
    amount: new Prisma.Decimal(100),
    type: 'EXPENSE',
    frequency: 'DAILY',
    startDate: day('2026-01-01'),
    nextExecutionDate: day('2026-01-01'),
    endDate,
    isActive: true,
    timeZone: 'UTC',
    currency: 'VND',
    version: 1,
    name: 'Rent',
    note: null,
  };
  const wallet = {
    id: 'w1',
    userId: 'u1',
    name: 'Cash',
    currency: 'VND',
    balance: new Prisma.Decimal(balance),
  };
  const history: any[] = [],
    created: Date[] = [];
  const category = {
    id: 'c1',
    name: 'Rent',
    type: 'EXPENSE',
    isArchived: false,
    userId: 'u1',
  };
  const tx: any = {
    $queryRaw: jest.fn(async () => [row]),
    recurringTransaction: {
      findUnique: jest.fn(async () => row),
      update: jest.fn(async ({ data }) => {
        Object.assign(row, {
          ...data,
          version: data.version
            ? row.version + data.version.increment
            : row.version,
        });
        return row;
      }),
    },
    recurringExecution: {
      findUnique: jest.fn(async ({ where }) =>
        history.find((h) => h.requestId === where.requestId),
      ),
      findFirst: jest.fn(async ({ where }) =>
        history.find(
          (h) =>
            h.recurringTransactionId === where.recurringTransactionId &&
            h.status === 'FAILED' &&
            h.scheduledFor.getTime() === where.scheduledFor.getTime(),
        ),
      ),
      create: jest.fn(async ({ data }) => {
        const h = { id: `h${history.length}`, ...data };
        history.push(h);
        return h;
      }),
    },
    wallet: {
      findFirst: jest.fn(async () => wallet),
      findUnique: jest.fn(async () => wallet),
      updateMany: jest.fn(async ({ data }) => {
        if (data.balance.decrement && wallet.balance.lt(data.balance.decrement))
          return { count: 0 };
        wallet.balance = data.balance.decrement
          ? wallet.balance.minus(data.balance.decrement)
          : wallet.balance.plus(data.balance.increment);
        return { count: 1 };
      }),
    },
    category: {
      findFirst: jest.fn(async () => category),
      findUnique: jest.fn(async () => category),
    },
    user: { findUnique: jest.fn(async () => ({ status: 'ACTIVE' })) },
    transaction: {
      create: jest.fn(async ({ data }) => {
        created.push(data.transactionDate);
        return { id: `t${created.length}`, ...data };
      }),
    },
  };
  const prisma: any = {
    recurringTransaction: { findMany: jest.fn(async () => [{ ...row }]) },
    $transaction: jest.fn(async (fn) => fn(tx)),
  };
  const monitoring = {
    start: jest.fn().mockResolvedValue('run'),
    finish: jest.fn().mockResolvedValue(undefined),
  };
  const service = new RecurringTransactionsService(prisma, monitoring as never);
  return { service, prisma, monitoring, row, history, created, wallet };
}

describe('Recurring schedule calendar', () => {
  it('keeps the original month-end anchor after February', () => {
    const start = day('2024-01-31');
    const feb = nextOccurrence(start, 'MONTHLY', start, 'UTC');
    expect(feb).toEqual(day('2024-02-29'));
    expect(nextOccurrence(start, 'MONTHLY', feb, 'UTC')).toEqual(
      day('2024-03-31'),
    );
  });
  it('restores leap-day anniversaries in leap years', () => {
    const start = day('2024-02-29');
    expect(nextOccurrence(start, 'YEARLY', day('2027-02-28'), 'UTC')).toEqual(
      day('2028-02-29'),
    );
  });
  it('keeps wall-clock time across DST and restores the hour after a gap', () => {
    const start = new Date('2026-03-07T07:30:00Z'); // 02:30 New York
    const gap = nextOccurrence(start, 'DAILY', start, 'America/New_York');
    expect(gap.toISOString()).toBe('2026-03-08T07:30:00.000Z');
    expect(
      nextOccurrence(start, 'DAILY', gap, 'America/New_York').toISOString(),
    ).toBe('2026-03-09T06:30:00.000Z');
  });
  it('uses the earlier occurrence in an autumn repeated hour', () => {
    const start = new Date('2026-10-31T05:30:00Z');
    expect(
      nextOccurrence(start, 'DAILY', start, 'America/New_York').toISOString(),
    ).toBe('2026-11-01T05:30:00.000Z');
  });
});

describe('RecurringTransactionsService.processDue', () => {
  it('books missed occurrences on their scheduled dates', async () => {
    const { service, created, wallet } = setup();
    expect(await service.processDue(day('2026-01-03'))).toEqual({
      executed: 3,
      skipped: 0,
    });
    expect(created).toEqual([
      day('2026-01-01'),
      day('2026-01-02'),
      day('2026-01-03'),
    ]);
    expect(Number(wallet.balance)).toBe(700);
  });
  it('retains a failed occurrence and its reason without overdrawing', async () => {
    const { service, wallet, row, history, monitoring } = setup(150);
    expect(await service.processDue(day('2026-01-05'))).toEqual({
      executed: 1,
      skipped: 1,
    });
    expect(Number(wallet.balance)).toBe(50);
    expect(row.nextExecutionDate).toEqual(day('2026-01-02'));
    expect(history[1].errorCode).toBe('INSUFFICIENT_BALANCE');
    expect(monitoring.finish).toHaveBeenCalledWith('run', {
      processed: 1,
      skipped: 1,
      failed: 0,
      errorCode: 'INSUFFICIENT_BALANCE',
    });
  });
  it('does not run beyond the inclusive end date', async () => {
    const { service, row } = setup(1000, day('2026-01-02'));
    expect((await service.processDue(day('2026-01-10'))).executed).toBe(2);
    expect(row.isActive).toBe(false);
  });
  it('ignores a stale occurrence claimed by another worker', async () => {
    const { service, prisma, row } = setup();
    prisma.recurringTransaction.findMany.mockResolvedValueOnce([
      { ...row, nextExecutionDate: day('2025-12-31') },
    ]);
    expect((await service.processDue(day('2026-01-01'))).executed).toBe(0);
  });
  it('limits catch-up to 31 occurrences per schedule per pass', async () => {
    const { service, created } = setup(100000);
    expect((await service.processDue(day('2026-05-01'))).executed).toBe(31);
    expect(created).toHaveLength(31);
  });
  it('records failures and keeps processing other schedules', async () => {
    const { service, prisma, row, monitoring } = setup();
    prisma.recurringTransaction.findMany.mockResolvedValueOnce([
      { ...row, id: 'bad' },
      { ...row },
    ]);
    prisma.$transaction.mockRejectedValueOnce(new Error('failed booking'));
    expect((await service.processDue(day('2026-01-01'))).executed).toBe(1);
    expect(monitoring.finish).toHaveBeenCalledWith('run', {
      processed: 1,
      skipped: 0,
      failed: 1,
      errorCode: 'RECURRING_EXECUTION_FAILED',
    });
  });
  it('releases the overlap guard after a load failure', async () => {
    const { service, prisma, monitoring } = setup();
    prisma.recurringTransaction.findMany.mockRejectedValueOnce(
      new Error('database unavailable'),
    );
    await service.processDue(day('2026-01-01'));
    expect(monitoring.finish).toHaveBeenCalledWith('run', {
      processed: 0,
      skipped: 0,
      failed: 1,
      errorCode: 'RECURRING_LOAD_FAILED',
    });
    expect((await service.processDue(day('2026-01-01'))).executed).toBe(1);
  });
});
