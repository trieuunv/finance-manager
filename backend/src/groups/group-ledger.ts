import { Prisma } from '@prisma/client';

type Money = Prisma.Decimal | string | number;
export type LedgerExpense = {
  payerId: string;
  walletId: string | null;
  amount: Money;
  shares: { memberId: string; amount: Money }[];
};
export type LedgerSettlement = {
  fromMemberId: string;
  toMemberId: string;
  amount: Money;
};

export function equalShares(amount: number, memberIds: string[]) {
  if (!memberIds.length || new Set(memberIds).size !== memberIds.length)
    throw new Error('Invalid participants');
  const cents = new Prisma.Decimal(amount).times(100).toNumber();
  if (!Number.isSafeInteger(cents) || cents < memberIds.length)
    throw new Error('Amount is too small to split');
  const base = Math.floor(cents / memberIds.length);
  return memberIds.map((memberId, i) => ({
    memberId,
    amount: new Prisma.Decimal(
      base + (i < cents % memberIds.length ? 1 : 0),
    ).div(100),
  }));
}

// Positive = receives money; negative = owes money. Shared-fund spending creates no personal debt.
export function groupBalances(
  memberIds: string[],
  expenses: LedgerExpense[],
  settlements: LedgerSettlement[],
) {
  const balances = new Map(memberIds.map((id) => [id, new Prisma.Decimal(0)]));
  const add = (id: string, amount: Prisma.Decimal) => {
    if (!balances.has(id))
      throw new Error('Ledger references an unknown member');
    balances.set(id, balances.get(id)!.plus(amount));
  };
  for (const expense of expenses) {
    if (expense.walletId) continue;
    add(expense.payerId, new Prisma.Decimal(expense.amount));
    for (const share of expense.shares)
      add(share.memberId, new Prisma.Decimal(share.amount).negated());
  }
  for (const payment of settlements) {
    add(payment.fromMemberId, new Prisma.Decimal(payment.amount));
    add(payment.toMemberId, new Prisma.Decimal(payment.amount).negated());
  }
  return balances;
}

export function settlementSuggestions(balances: Map<string, Prisma.Decimal>) {
  const debtors = [...balances]
    .filter(([, n]) => n.isNegative())
    .map(([id, n]) => ({ id, amount: n.negated() }));
  const creditors = [...balances]
    .filter(([, n]) => n.isPositive())
    .map(([id, n]) => ({ id, amount: n }));
  const suggestions: {
    fromMemberId: string;
    toMemberId: string;
    amount: number;
  }[] = [];
  let d = 0,
    c = 0;
  while (d < debtors.length && c < creditors.length) {
    const amount = Prisma.Decimal.min(debtors[d].amount, creditors[c].amount);
    suggestions.push({
      fromMemberId: debtors[d].id,
      toMemberId: creditors[c].id,
      amount: amount.toNumber(),
    });
    debtors[d].amount = debtors[d].amount.minus(amount);
    creditors[c].amount = creditors[c].amount.minus(amount);
    if (debtors[d].amount.isZero()) d++;
    if (creditors[c].amount.isZero()) c++;
  }
  return suggestions;
}
