import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { TransactionType } from '@prisma/client';
import { convertAmount, ExchangeRatesService } from '../exchange-rates/exchange-rates.service';
import { roundCurrency } from '../common/utils/currencies';

@Injectable()
export class ReportsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly exchangeRates: ExchangeRatesService,
  ) {}

  private async normalizeAmounts(transactions: any[], baseCurrency: string) {
    const lookups = new Map<string, Awaited<ReturnType<ExchangeRatesService['loadLookup']>>>();
    const missingRates = new Set<string>();
    const amounts = new Map<string, number | null>();
    for (const transaction of transactions) {
      if (transaction.type !== TransactionType.INCOME && transaction.type !== TransactionType.EXPENSE) continue;
      const from = transaction.wallet.currency;
      const day = transaction.transactionDate.toISOString().slice(0, 10);
      const key = `${day}:${from}:${baseCurrency}`;
      if (!lookups.has(key)) {
        lookups.set(
          key,
          await this.exchangeRates.loadLookup(
            [from, baseCurrency],
            transaction.transactionDate,
          ),
        );
      }
      const converted = convertAmount(
        Number(transaction.amount),
        from,
        baseCurrency,
        lookups.get(key)!,
      );
      amounts.set(transaction.id, converted);
      if (converted === null) missingRates.add(`${from} → ${baseCurrency}`);
    }
    return { amounts, missingRates: [...missingRates] };
  }

  async getSummary(userId: string, month?: number, year?: number) {
    const currentDate = new Date();
    const targetMonth = month ? Number(month) : currentDate.getMonth() + 1;
    const targetYear = year ? Number(year) : currentDate.getFullYear();

    const startOfMonth = new Date(targetYear, targetMonth - 1, 1);
    const endOfMonth = new Date(targetYear, targetMonth, 0, 23, 59, 59, 999);
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      select: { baseCurrency: true },
    });
    const baseCurrency = user?.baseCurrency || 'VND';

    const transactions = await this.prisma.transaction.findMany({
      where: {
        userId,
        transactionDate: {
          gte: startOfMonth,
          lte: endOfMonth,
        },
      },
      include: {
        category: { include: { parent: true } },
        wallet: { select: { currency: true } },
      },
    });
    const normalized = await this.normalizeAmounts(transactions, baseCurrency);

    let totalIncome = 0;
    let totalExpense = 0;

    const categoryMap: {
      [id: string]: {
        categoryName: string;
        categoryIcon: string;
        categoryColor: string;
        totalAmount: number;
      };
    } = {};

    for (const t of transactions) {
      const amount = normalized.amounts.get(t.id);
      if (amount === null || amount === undefined) continue;
      if (t.type === TransactionType.INCOME) {
        totalIncome += amount;
      } else if (t.type === TransactionType.EXPENSE) {
        totalExpense += amount;

        const category = t.category?.parent ?? t.category;
        const catName = category?.name || 'Khác';
        const catIcon = category?.icon || 'category';
        const catColor = category?.color || '#38BDF8';
        const catId = category?.id || 'other';

        if (!categoryMap[catId]) {
          categoryMap[catId] = {
            categoryName: catName,
            categoryIcon: catIcon,
            categoryColor: catColor,
            totalAmount: 0,
          };
        }
        categoryMap[catId].totalAmount += amount;
      }
    }

    const categoryBreakdown = Object.values(categoryMap)
      .map((item) => ({
        ...item,
        percentage: totalExpense > 0 ? Math.round((item.totalAmount / totalExpense) * 10000) / 100 : 0,
      }))
      .sort((a, b) => b.totalAmount - a.totalAmount);

    const netSavings = totalIncome - totalExpense;

    return {
      success: true,
      data: {
        period: `${targetMonth.toString().padStart(2, '0')}/${targetYear}`,
        month: targetMonth,
        year: targetYear,
        currency: baseCurrency,
        isComplete: normalized.missingRates.length === 0,
        missingRates: normalized.missingRates,
        totalIncome: normalized.missingRates.length ? null : roundCurrency(totalIncome, baseCurrency),
        totalExpense: normalized.missingRates.length ? null : roundCurrency(totalExpense, baseCurrency),
        netSavings: normalized.missingRates.length ? null : roundCurrency(netSavings, baseCurrency),
        categoryBreakdown: normalized.missingRates.length ? [] : categoryBreakdown,
      },
    };
  }

  async getCashFlow(
    userId: string,
    startDate?: string,
    endDate?: string,
    walletIds?: string[] | string,
  ) {
    const where: any = { userId };
    const user = await this.prisma.user.findUnique({ where: { id: userId }, select: { baseCurrency: true } });
    const baseCurrency = user?.baseCurrency || 'VND';

    if (startDate || endDate) {
      where.transactionDate = {};
      if (startDate) {
        where.transactionDate.gte = new Date(startDate);
      }
      if (endDate) {
        const end = new Date(endDate);
        end.setHours(23, 59, 59, 999);
        where.transactionDate.lte = end;
      }
    }

    if (walletIds) {
      const ids = Array.isArray(walletIds) ? walletIds : walletIds.split(',');
      where.walletId = { in: ids };
    }

    const transactions = await this.prisma.transaction.findMany({
      where,
      include: { category: { include: { parent: true } }, wallet: { select: { currency: true } } },
    });
    const normalized = await this.normalizeAmounts(transactions, baseCurrency);

    let totalIncome = 0;
    let totalExpense = 0;

    const categoryMap: {
      [id: string]: {
        categoryName: string;
        amount: number;
      };
    } = {};

    for (const t of transactions) {
      const amount = normalized.amounts.get(t.id);
      if (amount === null || amount === undefined) continue;
      if (t.type === TransactionType.INCOME) {
        totalIncome += amount;
      } else if (t.type === TransactionType.EXPENSE) {
        totalExpense += amount;
        const category = t.category?.parent ?? t.category;
        const catName = category?.name || 'Khác';
        const catId = category?.id || 'other';

        if (!categoryMap[catId]) {
          categoryMap[catId] = {
            categoryName: catName,
            amount: 0,
          };
        }
        categoryMap[catId].amount += amount;
      }
    }

    const netSavings = totalIncome - totalExpense;
    const savingsRatePercentage = totalIncome > 0
      ? Math.round((netSavings / totalIncome) * 10000) / 100
      : 0;

    const categoriesBreakdown = Object.values(categoryMap)
      .map((item) => ({
        categoryName: item.categoryName,
        amount: item.amount,
        percentage: totalExpense > 0 ? Math.round((item.amount / totalExpense) * 10000) / 100 : 0,
      }))
      .sort((a, b) => b.amount - a.amount);

    return {
      success: true,
      data: {
        currency: baseCurrency,
        isComplete: normalized.missingRates.length === 0,
        missingRates: normalized.missingRates,
        totalIncome: normalized.missingRates.length ? null : roundCurrency(totalIncome, baseCurrency),
        totalExpense: normalized.missingRates.length ? null : roundCurrency(totalExpense, baseCurrency),
        netSavings: normalized.missingRates.length ? null : roundCurrency(netSavings, baseCurrency),
        savingsRatePercentage: normalized.missingRates.length ? null : savingsRatePercentage,
        categoriesBreakdown: normalized.missingRates.length ? [] : categoriesBreakdown,
      },
    };
  }
}
