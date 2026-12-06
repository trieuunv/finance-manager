import { ReportsService } from './reports.service';

const makeService = (transactions: any[], lookup: any) => {
  const prisma = {
    user: { findUnique: jest.fn().mockResolvedValue({ baseCurrency: 'VND' }) },
    transaction: { findMany: jest.fn().mockResolvedValue(transactions) },
  };
  const rates = { loadLookup: jest.fn().mockResolvedValue(lookup) };
  return { service: new ReportsService(prisma as any, rates as any), prisma, rates };
};

describe('ReportsService currency normalization', () => {
  it('converts each wallet amount into base currency using the transaction-date lookup', async () => {
    const { service, rates } = makeService([
      { id: 'expense', amount: 2, type: 'EXPENSE', transactionDate: new Date('2026-05-02T10:00:00Z'), wallet: { currency: 'USD' }, category: { id: 'food', name: 'Food', parent: null } },
      { id: 'income', amount: 100000, type: 'INCOME', transactionDate: new Date('2026-05-03T10:00:00Z'), wallet: { currency: 'VND' }, category: null },
    ], { find: (from: string, to: string) => from === 'USD' && to === 'VND' ? 25000 : null });
    const result = await service.getSummary('u1', 5, 2026);
    expect(result.data).toMatchObject({ currency: 'VND', isComplete: true, totalIncome: 100000, totalExpense: 50000, netSavings: 50000 });
    expect(result.data.categoryBreakdown[0].totalAmount).toBe(50000);
    expect(rates.loadLookup).toHaveBeenCalledWith(['USD', 'VND'], expect.any(Date));
  });

  it('returns null totals and explains missing historical rates', async () => {
    const { service } = makeService([
      { id: 'expense', amount: 2, type: 'EXPENSE', transactionDate: new Date('2026-05-02T10:00:00Z'), wallet: { currency: 'EUR' }, category: { id: 'food', name: 'Food', parent: null } },
    ], { find: () => null });
    const result = await service.getSummary('u1', 5, 2026);
    expect(result.data.isComplete).toBe(false);
    expect(result.data.totalExpense).toBeNull();
    expect(result.data.categoryBreakdown).toEqual([]);
    expect(result.data.missingRates).toEqual(['EUR → VND']);
  });
});
