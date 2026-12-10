import { TransactionsService } from './transactions.service';

const makeWallet = (id: string, balance: number, currency = 'VND') => ({
  id,
  userId: 'u1',
  name: id,
  balance,
  currency,
});

describe('TransactionsService safe editing', () => {
  let service: TransactionsService;
  let prisma: any;
  let exchangeRates: any;
  let wallets: Map<string, any>;
  let transaction: any;
  let transactionUpdate: jest.Mock;
  let transactionDelete: jest.Mock;
  let lockQuery: jest.Mock;
  let linkedRecord: 'none' | 'recurring' | 'split-bill' | 'split-share';

  beforeEach(() => {
    wallets = new Map([
      ['source', makeWallet('source', 895)],
      ['destination', makeWallet('destination', 90)],
    ]);
    transaction = {
      id: 't1',
      userId: 'u1',
      walletId: 'source',
      destinationWalletId: 'destination',
      categoryId: null,
      type: 'TRANSFER',
      amount: 100,
      transferFee: 5,
      destinationAmount: 90,
      exchangeRate: 0.9,
      transactionDate: new Date('2026-05-01T00:00:00Z'),
      note: 'move',
    };
    linkedRecord = 'none';
    transactionUpdate = jest.fn(async ({ data }: any) => ({
      ...transaction,
      ...data,
    }));
    transactionDelete = jest.fn();
    lockQuery = jest.fn();
    const tx = {
      $queryRaw: lockQuery,
      transaction: {
        findFirst: jest.fn(async () => ({
          ...transaction,
          ...(linkedRecord === 'recurring'
            ? { recurringExecution: { id: 'execution' } }
            : {}),
          ...(linkedRecord === 'split-bill'
            ? { splitBill: { id: 'bill' } }
            : {}),
          ...(linkedRecord === 'split-share'
            ? { splitShare: { id: 'share' } }
            : {}),
        })),
        update: transactionUpdate,
        delete: transactionDelete,
      },
      wallet: {
        findFirst: jest.fn(
          async ({ where }: any) => wallets.get(where.id) ?? null,
        ),
        updateMany: jest.fn(async ({ where, data }: any) => {
          const wallet = wallets.get(where.id);
          if (!wallet || wallet.userId !== where.userId) return { count: 0 };
          const delta = data.balance.increment;
          if (where.balance?.gte != null && wallet.balance < where.balance.gte)
            return { count: 0 };
          wallet.balance += delta;
          return { count: 1 };
        }),
      },
      category: { findFirst: jest.fn().mockResolvedValue(null) },
    };
    prisma = {
      transaction: {
        findMany: jest.fn(),
        findFirst: jest.fn().mockResolvedValue(transaction),
      },
      tag: { findMany: jest.fn().mockResolvedValue([]) },
      $transaction: jest.fn(async (callback: any) => callback(tx)),
    };
    exchangeRates = {
      quote: jest.fn(
        async (amount: number, from: string, to: string, date: Date) => ({
          result: from === to ? amount : amount * 0.9,
          rate: from === to ? 1 : 0.9,
          effectiveDate: date,
        }),
      ),
    };
    service = new TransactionsService(prisma, exchangeRates);
  });

  it('deletes a transfer and restores its source fee and recipient amount atomically', async () => {
    await service.remove('u1', 't1');
    expect(wallets.get('source').balance).toBe(1000);
    expect(wallets.get('destination').balance).toBe(0);
    expect(transactionDelete).toHaveBeenCalledWith({ where: { id: 't1' } });
  });

  it('edits a transfer atomically and applies its converted destination amount', async () => {
    const result = await service.update('u1', 't1', {
      amount: 200,
      transferFee: 10,
      note: 'updated',
    } as any);
    expect(wallets.get('source').balance).toBe(790);
    expect(wallets.get('destination').balance).toBe(200);
    expect(result.data).toMatchObject({
      amount: 200,
      transferFee: 10,
      destinationAmount: 200,
      exchangeRate: 1,
    });
    expect(exchangeRates.quote).toHaveBeenCalledWith(
      200,
      'VND',
      'VND',
      transaction.transactionDate,
    );
  });

  it('locks the transaction row before applying an edit', async () => {
    await service.update('u1', 't1', { note: 'updated' } as any);
    expect(lockQuery).toHaveBeenCalled();
  });

  it('recalculates wallet balances for a cross-currency transfer edit', async () => {
    wallets.set('source', makeWallet('source', 895, 'USD'));
    wallets.set('destination', makeWallet('destination', 90, 'VND'));

    const result = await service.update('u1', 't1', {
      amount: 200,
      transferFee: 10,
    } as any);

    expect(wallets.get('source').balance).toBe(790);
    expect(wallets.get('destination').balance).toBe(180);
    expect(result.data.destinationAmount).toBe(180);
    expect(exchangeRates.quote).toHaveBeenCalledWith(
      200,
      'USD',
      'VND',
      transaction.transactionDate,
    );
  });

  it('reverses an expense and applies an income on the selected wallet', async () => {
    transaction = {
      id: 't1',
      userId: 'u1',
      walletId: 'source',
      categoryId: null,
      type: 'EXPENSE',
      amount: 100,
      transactionDate: new Date(),
      note: 'old',
    };
    wallets.set('source', makeWallet('source', 900));
    wallets.set('destination', makeWallet('destination', 10));

    const result = await service.update('u1', 't1', {
      walletId: 'destination',
      type: 'INCOME',
      amount: 200,
      note: 'new',
    } as any);

    expect(wallets.get('source').balance).toBe(1000);
    expect(wallets.get('destination').balance).toBe(210);
    expect(result.data).toMatchObject({
      walletId: 'destination',
      type: 'INCOME',
      amount: 200,
    });
  });

  it('does not persist an edit when the new expense cannot be funded', async () => {
    transaction = {
      id: 't1',
      userId: 'u1',
      walletId: 'source',
      categoryId: null,
      type: 'EXPENSE',
      amount: 100,
      transactionDate: new Date(),
      note: 'old',
    };
    wallets.set('source', makeWallet('source', 50));

    await expect(
      service.update('u1', 't1', { amount: 200 } as any),
    ).rejects.toThrow('Số dư trong ví không đủ');
    expect(transactionUpdate).not.toHaveBeenCalled();
  });

  it('rejects wallets that do not belong to the transaction owner', async () => {
    transaction = {
      id: 't1',
      userId: 'u1',
      walletId: 'source',
      categoryId: null,
      type: 'EXPENSE',
      amount: 100,
      transactionDate: new Date(),
      note: 'old',
    };

    await expect(
      service.update('u1', 't1', { walletId: 'other-user-wallet' } as any),
    ).rejects.toThrow('không tồn tại hoặc không thuộc về người dùng');
    expect(wallets.get('source').balance).toBe(895);
    expect(wallets.get('destination').balance).toBe(90);
    expect(transactionUpdate).not.toHaveBeenCalled();
  });

  it('rejects edits to transactions linked to recurring executions', async () => {
    linkedRecord = 'recurring';

    await expect(
      service.update('u1', 't1', { note: 'manual' } as any),
    ).rejects.toThrow('được liên kết');
    expect(wallets.get('source').balance).toBe(895);
    expect(transactionUpdate).not.toHaveBeenCalled();
  });

  it('rejects edits to transactions linked to a split bill or settlement', async () => {
    for (const type of ['split-bill', 'split-share'] as const) {
      linkedRecord = type;
      await expect(
        service.update('u1', 't1', { note: 'manual' } as any),
      ).rejects.toThrow('được liên kết');
    }
    expect(transactionUpdate).not.toHaveBeenCalled();
  });

  it('does not delete an income if reversing it would make the wallet negative', async () => {
    transaction = {
      id: 't1',
      userId: 'u1',
      walletId: 'destination',
      categoryId: null,
      type: 'INCOME',
      amount: 90,
      transactionDate: new Date(),
      note: 'income',
    };
    wallets.set('destination', makeWallet('destination', 50));

    await expect(service.remove('u1', 't1')).rejects.toThrow(
      'Số dư trong ví không đủ',
    );
    expect(transactionDelete).not.toHaveBeenCalled();
  });
});
