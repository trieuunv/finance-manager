import { TransactionsService } from './transactions.service';

const makeWallet = (id: string, balance: number, currency = 'VND') => ({ id, userId: 'u1', name: id, balance, currency });

describe('TransactionsService transfer reversibility', () => {
  let service: TransactionsService;
  let prisma: any;
  let exchangeRates: any;
  let wallets: Map<string, any>;
  let transaction: any;

  beforeEach(() => {
    wallets = new Map([['source', makeWallet('source', 895)], ['destination', makeWallet('destination', 90)]]);
    transaction = { id: 't1', userId: 'u1', walletId: 'source', destinationWalletId: 'destination', type: 'TRANSFER', amount: 100, transferFee: 5, destinationAmount: 90, exchangeRate: 0.9, transactionDate: new Date('2026-05-01T00:00:00Z'), note: 'move' };
    prisma = {
      transaction: {
        findFirst: jest.fn().mockResolvedValue(transaction),
        update: jest.fn(async ({ data }: any) => ({ ...transaction, ...data })),
        delete: jest.fn(),
      },
      wallet: {
        findFirst: jest.fn(({ where }: any) => Promise.resolve(wallets.get(where.id) ?? null)),
      },
      $transaction: jest.fn(async (callback: any) => callback({
        wallet: {
          update: jest.fn(async ({ where, data }: any) => {
            const wallet = wallets.get(where.id);
            wallet.balance += data.balance.increment ?? -data.balance.decrement;
            return wallet;
          }),
          updateMany: jest.fn(async ({ where, data }: any) => {
            const wallet = wallets.get(where.id);
            const delta = data.balance.increment;
            if (wallet.balance < -delta) return { count: 0 };
            wallet.balance += delta;
            return { count: 1 };
          }),
        },
        transaction: {
          delete: jest.fn(),
          update: jest.fn(async ({ data }: any) => ({ ...transaction, ...data })),
        },
      })),
    };
    exchangeRates = {
      quote: jest.fn(async (amount: number, from: string, to: string, date: Date) => ({
        result: from === to ? amount : amount * 0.9,
        rate: from === to ? 1 : 0.9,
        effectiveDate: date,
      })),
    };
    service = new TransactionsService(prisma, exchangeRates);
  });

  it('deletes a transfer and restores its source fee and recipient amount', async () => {
    await service.remove('u1', 't1');
    expect(wallets.get('source').balance).toBe(1000);
    expect(wallets.get('destination').balance).toBe(0);
    expect(prisma.transaction.delete).not.toHaveBeenCalled();
  });

  it('edits a transfer atomically and applies the new fee and converted recipient amount', async () => {
    const result = await service.update('u1', 't1', { amount: 200, transferFee: 10, note: 'updated' } as any);
    expect(wallets.get('source').balance).toBe(790);
    expect(wallets.get('destination').balance).toBe(200);
    expect(result.data).toMatchObject({ amount: 200, transferFee: 10, destinationAmount: 200, exchangeRate: 1 });
    expect(exchangeRates.quote).toHaveBeenCalledWith(200, 'VND', 'VND', transaction.transactionDate);
  });
});
