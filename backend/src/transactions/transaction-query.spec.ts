import { ValidationPipe } from '@nestjs/common';
import { TransactionQueryDto } from './dto/transaction-query.dto';
import { SaveSearchDto } from './dto/saved-search.dto';
import { transactionQuery } from './transaction-query';

describe('Transaction search validation', () => {
  const pipe = new ValidationPipe({
    whitelist: true,
    transform: true,
    forbidNonWhitelisted: true,
  });
  const query = (value: unknown) =>
    pipe.transform(value, {
      type: 'query',
      metatype: TransactionQueryDto,
    }) as Promise<TransactionQueryDto>;
  const saved = (value: unknown) =>
    pipe.transform(value, {
      type: 'body',
      metatype: SaveSearchDto,
    }) as Promise<SaveSearchDto>;

  it('accepts inclusive amount boundaries and normalizes text and numeric query strings', async () => {
    const value = await query({
      minAmount: '0',
      maxAmount: '123.45',
      search: ' Coffee ',
      limit: '5',
    });
    expect(value).toMatchObject({
      minAmount: 0,
      maxAmount: 123.45,
      search: 'Coffee',
      limit: 5,
    });
    expect(transactionQuery('owner', value).where).toMatchObject({
      userId: 'owner',
      amount: { gte: 0, lte: 123.45 },
    });
  });

  it.each([
    { minAmount: '-1' },
    { maxAmount: 'NaN' },
    { maxAmount: 'Infinity' },
    { minAmount: '1.234' },
    { type: 'ALL' },
    { currency: 'usd' },
    { sortBy: 'userId' },
    { sortOrder: 'drop' },
    { limit: '0' },
    { limit: '1001' },
    { startDate: '2026-02-30' },
    { endDate: 'tomorrow' },
    { walletId: ['a', 'b'] },
    { userId: 'someone-else' },
  ])('rejects invalid query %j', async (value) => {
    await expect(query(value)).rejects.toThrow();
  });

  it('validates saved filters with the same rules and rejects extra nested keys', async () => {
    expect(
      await saved({
        name: ' Travel ',
        filters: { minAmount: 0, sortBy: 'amount', sortOrder: 'asc' },
      }),
    ).toMatchObject({ name: 'Travel', filters: { minAmount: 0 } });
    for (const value of [
      { name: ' ', filters: {} },
      { name: 'x' },
      { name: 'x', filters: null },
      { name: 'x', filters: [] },
      { name: 'x', filters: { userId: 'other' } },
      { name: 'x', filters: { limit: 5 } },
      { name: 'x', filters: { sortBy: 'password' } },
    ])
      await expect(saved(value)).rejects.toThrow();
  });

  it('includes the end calendar day and preserves exact timestamp boundaries', () => {
    expect(
      transactionQuery('u', {
        startDate: '2026-12-04T18:00:00Z',
        endDate: '2026-12-04',
      }).where.transactionDate,
    ).toEqual({
      gte: new Date('2026-12-04T18:00:00Z'),
      lt: new Date('2026-12-05'),
    });
    expect(
      transactionQuery('u', { startDate: '2026-12-01', endDate: '2026-12-04' })
        .where.transactionDate,
    ).toEqual({ gte: new Date('2026-12-01'), lt: new Date('2026-12-05') });
    expect(
      transactionQuery('u', { endDate: '2026-12-04T16:59:59.999Z' }).where
        .transactionDate,
    ).toEqual({ lte: new Date('2026-12-04T16:59:59.999Z') });
    expect(() =>
      transactionQuery('u', { startDate: '2026-12-05', endDate: '2026-12-04' }),
    ).toThrow();
    expect(() =>
      transactionQuery('u', { minAmount: 2, maxAmount: 1 }),
    ).toThrow();
  });

  it('uses stable tie breakers for both sort fields', () => {
    expect(transactionQuery('u', {}).orderBy).toEqual([
      { transactionDate: 'desc' },
      { id: 'desc' },
    ]);
    expect(
      transactionQuery('u', { sortBy: 'amount', sortOrder: 'asc' }).orderBy,
    ).toEqual([{ amount: 'asc' }, { transactionDate: 'desc' }, { id: 'desc' }]);
  });
});
