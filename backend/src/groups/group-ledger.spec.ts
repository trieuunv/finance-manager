import { Prisma } from '@prisma/client';
import {
  equalShares,
  groupBalances,
  settlementSuggestions,
} from './group-ledger';

describe('group ledger', () => {
  it('splits integer cents exactly including repeating decimals', () => {
    const shares = equalShares(100, ['a', 'b', 'c']);
    expect(shares.map((s) => s.amount.toString())).toEqual([
      '33.34',
      '33.33',
      '33.33',
    ]);
    expect(
      shares
        .reduce((sum, s) => sum.plus(s.amount), new Prisma.Decimal(0))
        .toString(),
    ).toBe('100');
    expect(() => equalShares(0.01, ['a', 'b'])).toThrow();
    expect(() => equalShares(10, ['a', 'a'])).toThrow();
  });

  it('nets several payers and ignores shared-fund spending', () => {
    const balances = groupBalances(
      ['a', 'b', 'c'],
      [
        {
          payerId: 'a',
          walletId: null,
          amount: 90,
          shares: equalShares(90, ['a', 'b', 'c']),
        },
        {
          payerId: 'b',
          walletId: null,
          amount: 30,
          shares: equalShares(30, ['a', 'b', 'c']),
        },
        { payerId: 'c', walletId: 'fund', amount: 500, shares: [] },
      ],
      [],
    );
    expect([...balances.values()].map((n) => n.toNumber())).toEqual([
      50, -10, -40,
    ]);
    const suggestions = settlementSuggestions(balances);
    expect(suggestions).toEqual([
      { fromMemberId: 'b', toMemberId: 'a', amount: 10 },
      { fromMemberId: 'c', toMemberId: 'a', amount: 40 },
    ]);
  });

  it('partial settlements reduce debt exactly without inflating spending', () => {
    const expenses = [
      {
        payerId: 'a',
        walletId: null,
        amount: 10,
        shares: equalShares(10, ['a', 'b']),
      },
    ];
    const balances = groupBalances(['a', 'b'], expenses, [
      { fromMemberId: 'b', toMemberId: 'a', amount: '1.23' },
    ]);
    expect(balances.get('a')!.toString()).toBe('3.77');
    expect(balances.get('b')!.toString()).toBe('-3.77');
    const cleared = groupBalances(['a', 'b'], expenses, [
      { fromMemberId: 'b', toMemberId: 'a', amount: '1.23' },
      { fromMemberId: 'b', toMemberId: 'a', amount: '3.77' },
    ]);
    expect(settlementSuggestions(cleared)).toEqual([]);
  });
});
