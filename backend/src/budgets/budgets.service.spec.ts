import { BadRequestException, NotFoundException } from '@nestjs/common';
import { BudgetsService } from './budgets.service';

const makePrisma = () => ({
  budget: { findMany: jest.fn(), findFirst: jest.fn(), create: jest.fn(), update: jest.fn(), delete: jest.fn() },
  category: { findFirst: jest.fn(), findMany: jest.fn() },
  transaction: { findMany: jest.fn() },
  user: { findUnique: jest.fn() },
});

describe('BudgetsService', () => {
  let prisma: ReturnType<typeof makePrisma>;
  let rates: { loadLookup: jest.Mock };
  let service: BudgetsService;
  const budget = (over: Record<string, any> = {}) => ({ id: 'b1', userId: 'u1', categoryId: 'c1', limitAmount: 1000, currency: 'VND', ...over });
  const spending = (amount: number, currency = 'VND') => [{ amount, wallet: { currency }, transactionDate: new Date('2026-05-05T12:00:00Z') }];

  beforeEach(() => {
    prisma = makePrisma();
    prisma.category.findMany.mockResolvedValue([]);
    prisma.transaction.findMany.mockResolvedValue([]);
    rates = { loadLookup: jest.fn().mockResolvedValue({ find: () => null }) };
    service = new BudgetsService(prisma as any, rates as any);
  });

  describe('findAll', () => {
    const run = async (spent: number | null) => {
      prisma.budget.findMany.mockResolvedValue([budget()]);
      prisma.transaction.findMany.mockResolvedValue(spent == null ? [] : spending(spent));
      return (await service.findAll('u1', 5, 2026)).data[0];
    };
    it('calculates status below 80%', async () => { const b = await run(799); expect(b.status).toBe('OK'); expect(b.remaining).toBe(201); });
    it('warns at 80%', async () => { expect((await run(800)).status).toBe('WARNING'); });
    it('marks 100%+ as danger and clamps remaining', async () => { const b = await run(1500); expect(b.status).toBe('DANGER'); expect(b.percentage).toBe(150); expect(b.remaining).toBe(0); });
    it('handles no spending', async () => { expect((await run(null)).spent).toBe(0); });
    it('includes active child categories in parent budget', async () => {
      prisma.budget.findMany.mockResolvedValue([budget({ categoryId: 'parent' })]);
      prisma.category.findMany.mockResolvedValue([{ id: 'child' }]);
      await service.findAll('u1', 5, 2026);
      expect(prisma.transaction.findMany).toHaveBeenCalledWith(expect.objectContaining({ where: expect.objectContaining({ categoryId: { in: ['parent', 'child'] } }) }));
    });
    it('converts spending using historical rates into the budget currency', async () => {
      prisma.budget.findMany.mockResolvedValue([budget({ currency: 'USD' })]);
      prisma.transaction.findMany.mockResolvedValue(spending(2, 'EUR'));
      rates.loadLookup.mockResolvedValue({ find: (from: string, to: string) => from === 'EUR' && to === 'USD' ? 1.1 : null });
      expect((await service.findAll('u1', 5, 2026)).data[0].spent).toBe(2.2);
      expect(rates.loadLookup).toHaveBeenCalledWith(['EUR', 'USD'], expect.any(Date));
    });
    it('does not show a complete total when the historical rate is missing', async () => {
      prisma.budget.findMany.mockResolvedValue([budget({ currency: 'USD' })]);
      prisma.transaction.findMany.mockResolvedValue(spending(2, 'EUR'));
      const result = (await service.findAll('u1', 5, 2026)).data[0];
      expect(result.isComplete).toBe(false);
      expect(result.spent).toBeNull();
      expect(result.missingRates).toContain('EUR → USD');
    });
  });

  describe('createOrUpdate', () => {
    const dto = { categoryId: 'c1', limitAmount: 500, month: 5, year: 2026 } as any;
    beforeEach(() => { prisma.user.findUnique.mockResolvedValue({ baseCurrency: 'USD' }); });
    it('requires category and positive budget limit', async () => {
      await expect(service.createOrUpdate('u1', { ...dto, categoryId: undefined })).rejects.toThrow(BadRequestException);
      await expect(service.createOrUpdate('u1', { ...dto, limitAmount: 0 })).rejects.toThrow('lớn hơn 0');
    });
    it('rejects unknown category', async () => {
      prisma.category.findFirst.mockResolvedValue(null);
      await expect(service.createOrUpdate('u1', dto)).rejects.toThrow(NotFoundException);
    });
    it('creates budget in the current base currency', async () => {
      prisma.category.findFirst.mockResolvedValue({ id: 'c1' });
      prisma.budget.findFirst.mockResolvedValue(null);
      prisma.budget.create.mockResolvedValue(budget({ currency: 'USD' }));
      await service.createOrUpdate('u1', dto);
      expect(prisma.budget.create.mock.calls[0][0].data).toMatchObject({ userId: 'u1', currency: 'USD', limitAmount: 500, notifyAt80: true, notifyAt100: true });
    });
    it('keeps the currency and notification flags of an existing budget', async () => {
      prisma.category.findFirst.mockResolvedValue({ id: 'c1' });
      prisma.budget.findFirst.mockResolvedValue(budget({ currency: 'EUR', notifyAt80: false, notifyAt100: true }));
      prisma.budget.update.mockResolvedValue(budget({ currency: 'EUR' }));
      await service.createOrUpdate('u1', dto);
      expect(prisma.budget.update.mock.calls[0][0].data).toMatchObject({ currency: 'EUR', notifyAt80: false, notifyAt100: true });
    });
  });

  describe('remove', () => {
    it('404 when not owned', async () => { prisma.budget.findFirst.mockResolvedValue(null); await expect(service.remove('u1', 'b1')).rejects.toThrow(NotFoundException); });
    it('deletes owned budget', async () => { prisma.budget.findFirst.mockResolvedValue({ id: 'b1' }); await service.remove('u1', 'b1'); expect(prisma.budget.delete).toHaveBeenCalledWith({ where: { id: 'b1' } }); });
  });
});
