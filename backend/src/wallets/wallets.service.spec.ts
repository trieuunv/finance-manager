import { BadRequestException, ConflictException, NotFoundException } from '@nestjs/common';
import { WalletsService } from './wallets.service';

const wallet = (over: Record<string, any> = {}) => ({ id: 'w1', userId: 'u1', name: 'Cash', type: 'CASH', balance: 1000, currency: 'VND', isExcludedFromTotal: false, ...over });

describe('WalletsService currency handling', () => {
  let prisma: any;
  let rates: any;
  let service: WalletsService;
  let wallets: Map<string, any>;

  beforeEach(() => {
    wallets = new Map([['w1', wallet({ id: 'w1', balance: 1000 })], ['w2', wallet({ id: 'w2', balance: 0 })]]);
    prisma = {
      wallet: {
        findFirst: jest.fn(({ where }: any) => Promise.resolve(wallets.get(where.id) ?? null)),
        findMany: jest.fn(),
        findUnique: jest.fn(({ where }: any) => Promise.resolve(wallets.get(where.id))),
        updateMany: jest.fn(async ({ where, data }: any) => {
          const current = wallets.get(where.id);
          if (where.currency && current.currency !== where.currency) return { count: 0 };
          if (data.balance.decrement !== undefined) {
            if (current.balance < data.balance.decrement) return { count: 0 };
            current.balance -= data.balance.decrement;
          } else {
            current.balance += data.balance.increment;
          }
          return { count: 1 };
        }),
        update: jest.fn(async ({ where, data }: any) => {
          const current = wallets.get(where.id);
          current.balance += data.balance.increment;
          return current;
        }),
        create: jest.fn(), delete: jest.fn(),
      },
      user: { findUnique: jest.fn() },
      savingsGoal: { findMany: jest.fn().mockResolvedValue([]) },
      recurringTransaction: { count: jest.fn().mockResolvedValue(0) },
      debtLoan: { findMany: jest.fn().mockResolvedValue([]), count: jest.fn().mockResolvedValue(0) },
      debtPayment: { count: jest.fn().mockResolvedValue(0) },
      transaction: { findUnique: jest.fn().mockResolvedValue(null), create: jest.fn(async ({ data }: any) => ({ id: 't1', ...data })) },
      $transaction: jest.fn(async (callback: any) => callback(prisma)),
    };
    rates = {
      loadLookup: jest.fn().mockResolvedValue({ find: (from: string, to: string) => from === 'USD' && to === 'VND' ? 25000 : null }),
      quote: jest.fn(async (amount: number, from: string, to: string, date = new Date()) => from === to
        ? { result: amount, rate: 1, effectiveDate: date }
        : from === 'USD' && to === 'VND'
          ? { result: amount * 25000, rate: 25000, effectiveDate: date }
          : from === 'VND' && to === 'USD'
            ? { result: amount / 25000, rate: 1 / 25000, effectiveDate: date }
          : null),
    };
    service = new WalletsService(prisma, rates);
  });

  it('reports an incomplete net worth instead of a partial total', async () => {
    prisma.wallet.findMany.mockResolvedValue([wallet({ id: 'eur', balance: 5, currency: 'EUR' })]);
    prisma.user.findUnique.mockResolvedValue({ baseCurrency: 'VND' });
    rates.loadLookup.mockResolvedValue({ find: () => null });
    const result = await service.findAll('u1');
    expect(result.netWorth).toBeNull();
    expect(result.partialNetWorth).toBe(0);
    expect(result.missingRates).toEqual(['EUR']);
    expect(result.isComplete).toBe(false);
  });

  it('includes reserved savings in net worth, including cancelled goals', async () => {
    prisma.wallet.findMany.mockResolvedValue([wallet({ balance: 600 })]);
    prisma.user.findUnique.mockResolvedValue({ baseCurrency: 'VND' });
    prisma.savingsGoal.findMany.mockResolvedValue([
      { currentAmount: 400, currency: 'VND' },
      { currentAmount: 0, currency: 'EUR' },
    ]);
    const result = await service.findAll('u1');
    expect(result.netWorth).toBe(1000);
    expect(prisma.savingsGoal.findMany.mock.calls[0][0].where).toEqual({
      userId: 'u1',
    });
  });

  it('counts outstanding borrowed principal as liabilities and lent principal as assets', async () => {
    prisma.wallet.findMany.mockResolvedValue([wallet({ balance: 600 })]);
    prisma.user.findUnique.mockResolvedValue({ baseCurrency: 'VND' });
    prisma.debtLoan.findMany.mockResolvedValue([
      { remainingAmount: 100, currency: 'VND', type: 'BORROWED' },
      { remainingAmount: 1, currency: 'USD', type: 'LENT' },
    ]);
    const result = await service.findAll('u1');
    expect(result.netWorth).toBe(25500);
    expect(result.isComplete).toBe(true);
  });

  it('blocks deletion of a wallet that retains repayment history', async () => {
    prisma.debtPayment.count.mockResolvedValue(1);
    await expect(service.remove('u1', 'w1')).rejects.toBeInstanceOf(BadRequestException);
    expect(prisma.wallet.delete).not.toHaveBeenCalled();
  });

  it('debits transfer amount plus fee and credits the same-currency amount atomically', async () => {
    const result = await service.transfer('u1', { sourceWalletId: 'w1', destinationWalletId: 'w2', amount: 100, transferFee: 5, requestId: 'req-1' } as any);
    expect(wallets.get('w1').balance).toBe(895);
    expect(wallets.get('w2').balance).toBe(100);
    expect(result.data.transferFee).toBe(5);
    expect(prisma.transaction.create.mock.calls[0][0].data).toMatchObject({ amount: 100, transferFee: 5, destinationAmount: 100, transferRequestId: 'req-1' });
  });

  it('converts recipient amount to destination currency and persists the quote', async () => {
    wallets.set('w1', wallet({ id: 'w1', balance: 1000000 }));
    wallets.set('w2', wallet({ id: 'w2', balance: 0, currency: 'USD' }));
    const result = await service.transfer('u1', { sourceWalletId: 'w1', destinationWalletId: 'w2', amount: 50000, transferFee: 1000, requestId: 'req-2' } as any);
    expect(wallets.get('w1').balance).toBe(949000);
    expect(wallets.get('w2').balance).toBe(2);
    expect(result.data.destinationAmount).toBe(2);
    expect(prisma.transaction.create.mock.calls[0][0].data.exchangeRate).toBe(1 / 25000);
  });

  it('rejects insufficient funds including the fee', async () => {
    wallets.set('w1', wallet({ id: 'w1', balance: 100 }));
    await expect(service.transfer('u1', { sourceWalletId: 'w1', destinationWalletId: 'w2', amount: 100, transferFee: 1, requestId: 'req-3' } as any)).rejects.toThrow(BadRequestException);
    expect(wallets.get('w2').balance).toBe(0);
  });

  it('rejects a retry key reused with a different payload', async () => {
    prisma.transaction.findUnique.mockResolvedValue({ id: 't-old', userId: 'u1', walletId: 'w1', destinationWalletId: 'w2', amount: 20, transferFee: 0 });
    await expect(service.transfer('u1', { sourceWalletId: 'w1', destinationWalletId: 'w2', amount: 30, requestId: 'req-same' } as any)).rejects.toThrow(ConflictException);
  });
});
