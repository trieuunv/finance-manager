import { DataService } from './data.service';
import { createHash } from 'node:crypto';

describe('DataService backup and restore', () => {
  const prisma: any = {
    user: { findUnique: jest.fn(), findUniqueOrThrow: jest.fn() },
    $transaction: jest.fn(),
  };
  const service = new DataService(prisma, {} as any);

  beforeEach(() => jest.clearAllMocks());

  it('creates a versioned personal backup with a SHA-256 checksum', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      id: 'u1',
      email: 'a@example.com',
      fullName: 'A',
      baseCurrency: 'VND',
      avatarUrl: null,
      language: 'vi',
      createdAt: new Date('2026-01-01T00:00:00Z'),
    });
    const empty = jest.fn().mockResolvedValue([]);
    for (const name of [
      'wallet',
      'category',
      'transaction',
      'tag',
      'budget',
      'savingsGoal',
      'debtLoan',
      'recurringTransaction',
      'splitBill',
      'syncAuditLog',
    ])
      prisma[name] = { findMany: empty };
    const backup = await service.backup('u1');
    expect(backup.format).toBe('finance-manager-backup');
    expect(backup.version).toBe(1);
    expect(backup.checksum).toBe(
      createHash('sha256').update(JSON.stringify(backup.data)).digest('hex'),
    );
    expect(backup.data.user).not.toHaveProperty('password');
  });

  it('scopes exports to the current user and neutralizes CSV formulas', async () => {
    prisma.transaction = {
      findMany: jest.fn().mockResolvedValue([
        {
          transactionDate: new Date('2026-04-03T00:00:00.000Z'),
          type: 'EXPENSE',
          amount: { toString: () => '12.50' },
          wallet: { name: 'Cash', currency: 'VND' },
          destinationWallet: null,
          destinationAmount: null,
          category: { name: 'Food' },
          note: '=1+1',
        },
      ]),
    };
    const result = await service.exportTransactions('u1', { format: 'csv' });
    expect(prisma.transaction.findMany).toHaveBeenCalledWith(
      expect.objectContaining({ where: { userId: 'u1' } }),
    );
    expect(result.content).toContain("'=1+1");
    expect(result.contentType).toContain('text/csv');
  });

  it('skips an already imported CSV row and does not apply its balance delta twice', async () => {
    const date = new Date('2026-04-03T00:00:00.000Z');
    prisma.wallet = {
      findFirst: jest.fn().mockResolvedValue({ id: 'w1', balance: 90 }),
      findFirstOrThrow: jest.fn().mockResolvedValue({ id: 'w1', balance: 90 }),
    };
    prisma.category = { findMany: jest.fn().mockResolvedValue([]) };
    prisma.transaction = { count: jest.fn().mockResolvedValue(1) };
    const tx: any = {
      transaction: {
        findMany: jest
          .fn()
          .mockResolvedValue([
            {
              transactionDate: date,
              type: 'EXPENSE',
              amount: 10,
              note: 'coffee',
            },
          ]),
        create: jest.fn(),
      },
      wallet: {
        findUniqueOrThrow: jest.fn().mockResolvedValue({ balance: 90 }),
        update: jest.fn(),
      },
    };
    prisma.$transaction.mockImplementation(async (callback: any) =>
      callback(tx),
    );
    const result = await service.importCsv('u1', {
      walletId: 'w1',
      csv: 'date,amount,type,note\n2026-04-03,10.00,EXPENSE,coffee',
      mapping: { date: 0, amount: 1, type: 2, note: 3 },
    });
    expect(result).toMatchObject({ imported: 0, duplicates: 1 });
    expect(tx.transaction.create).not.toHaveBeenCalled();
    expect(tx.wallet.update).toHaveBeenCalledWith({
      where: { id: 'w1' },
      data: { balance: { increment: 0 } },
    });
  });

  it('rejects modified backup data before starting a restore transaction', async () => {
    await expect(
      service.restore('u1', {
        format: 'finance-manager-backup',
        version: 1,
        data: { wallets: [] },
        checksum: '0'.repeat(64),
        strategy: 'merge',
      }),
    ).rejects.toThrow('Checksum backup không hợp lệ');
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });

  it('restores a valid replace backup in one database transaction', async () => {
    const data = {
      user: {
        fullName: 'A',
        baseCurrency: 'VND',
        avatarUrl: null,
        language: 'vi',
      },
      wallets: [],
      categories: [],
      transactions: [],
      tags: [],
      budgets: [],
      savingsGoals: [],
      debtsLoans: [],
      recurringTransactions: [],
      splitBills: [],
      syncAuditLogs: [],
    };
    const checksum = createHash('sha256')
      .update(JSON.stringify(data))
      .digest('hex');
    const tx: any = {};
    for (const name of [
      'wallet',
      'category',
      'tag',
      'transaction',
      'budget',
      'savingsGoal',
      'debtLoan',
      'recurringTransaction',
      'splitBill',
      'syncAuditLog',
      'debtPayment',
      'savingsGoalContribution',
    ])
      tx[name] = {
        deleteMany: jest.fn().mockResolvedValue({ count: 0 }),
        findMany: jest.fn().mockResolvedValue([]),
      };
    tx.user = { update: jest.fn() };
    prisma.$transaction.mockImplementation(async (callback: any) =>
      callback(tx),
    );
    await expect(
      service.restore('u1', {
        format: 'finance-manager-backup',
        version: 1,
        data,
        checksum,
        strategy: 'replace',
      }),
    ).resolves.toMatchObject({ strategy: 'replace' });
    expect(prisma.$transaction).toHaveBeenCalledTimes(1);
    expect(tx.user.update).toHaveBeenCalledWith(
      expect.objectContaining({ where: { id: 'u1' } }),
    );
  });
});
