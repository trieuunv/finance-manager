import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CreateBudgetDto } from './dto/create-budget.dto';
import { TransactionType } from '@prisma/client';
import { convertAmount, ExchangeRatesService } from '../exchange-rates/exchange-rates.service';
import { roundCurrency } from '../common/utils/currencies';

@Injectable()
export class BudgetsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly exchangeRates: ExchangeRatesService,
  ) {}

  private async categoryTreeIds(categoryId: string): Promise<string[]> {
    const children = await this.prisma.category.findMany({
      where: { parentId: categoryId, isArchived: false },
      select: { id: true },
    });
    return [categoryId, ...children.map((category) => category.id)];
  }

  private serialize(b: any, spent: number, missingRates: string[] = []) {
    const limit = Number(b.limitAmount);
    const complete = missingRates.length === 0;
    const percentage = limit > 0 ? Math.round((spent / limit) * 10000) / 100 : 0;
    let status = complete ? 'OK' : 'INCOMPLETE';
    if (complete && percentage >= 100) status = 'DANGER';
    else if (complete && percentage >= 80) status = 'WARNING';

    return {
      ...b,
      amount: limit, // for backward compatibility with frontend
      limitAmount: limit,
      isComplete: complete,
      missingRates,
      spent: complete ? roundCurrency(spent, b.currency) : null,
      spentAmount: complete ? roundCurrency(spent, b.currency) : null,
      remaining: complete ? roundCurrency(Math.max(0, limit - spent), b.currency) : null,
      percentage: complete ? percentage : null,
      status,
    };
  }

  private async calculateSpent(userId: string, budget: any, start: Date, end: Date) {
    const transactions = await this.prisma.transaction.findMany({
      where: {
        userId,
        categoryId: { in: await this.categoryTreeIds(budget.categoryId) },
        type: TransactionType.EXPENSE,
        transactionDate: { gte: start, lte: end },
      },
      include: { wallet: { select: { currency: true } } },
    });
    let spent = 0;
    const missing = new Set<string>();
    const lookups = new Map<string, Awaited<ReturnType<ExchangeRatesService['loadLookup']>>>();
    for (const transaction of transactions) {
      const from = transaction.wallet.currency;
      // Same-currency spending needs no historical rate lookup. Skipping this
      // avoids one database query per transaction date for the common case.
      if (from === budget.currency) {
        spent += Number(transaction.amount);
        continue;
      }
      const day = transaction.transactionDate.toISOString().slice(0, 10);
      const key = `${day}:${from}:${budget.currency}`;
      if (!lookups.has(key)) {
        lookups.set(key, await this.exchangeRates.loadLookup([from, budget.currency], transaction.transactionDate));
      }
      const converted = convertAmount(
        Number(transaction.amount),
        from,
        budget.currency,
        lookups.get(key)!,
      );
      if (converted === null) missing.add(`${from} → ${budget.currency}`);
      else spent += converted;
    }
    return { spent, missingRates: [...missing] };
  }

  async findAll(userId: string, month?: number, year?: number) {
    const currentDate = new Date();
    const targetMonth = month ? Number(month) : currentDate.getMonth() + 1;
    const targetYear = year ? Number(year) : currentDate.getFullYear();

    const budgets = await this.prisma.budget.findMany({
      where: {
        userId,
        month: targetMonth,
        year: targetYear,
      },
      include: {
        category: true,
      },
      orderBy: { createdAt: 'desc' },
    });

    const startOfMonth = new Date(targetYear, targetMonth - 1, 1);
    const endOfMonth = new Date(targetYear, targetMonth, 0, 23, 59, 59, 999);

    const enriched = await Promise.all(
      budgets.map(async (b) => {
        const { spent, missingRates } = await this.calculateSpent(userId, b, startOfMonth, endOfMonth);
        return this.serialize(b, spent, missingRates);
      }),
    );

    return {
      success: true,
      data: enriched,
    };
  }

  async createOrUpdate(userId: string, dto: CreateBudgetDto) {
    if (!dto.categoryId) {
      throw new BadRequestException('Vui lòng chọn danh mục cho ngân sách');
    }

    const targetAmount = dto.limitAmount || dto.amount || 0;
    if (targetAmount <= 0) {
      throw new BadRequestException('Hạn mức ngân sách phải lớn hơn 0');
    }

    const category = await this.prisma.category.findFirst({
      where: { id: dto.categoryId, OR: [{ userId }, { userId: null }], isArchived: false, type: TransactionType.EXPENSE },
    });
    if (!category) {
      throw new NotFoundException('Danh mục không tồn tại');
    }

    const existing = await this.prisma.budget.findFirst({
      where: {
        userId,
        categoryId: dto.categoryId,
        month: dto.month,
        year: dto.year,
      },
    });
    const user = await this.prisma.user.findUnique({ where: { id: userId }, select: { baseCurrency: true } });
    const currency = existing?.currency ?? user?.baseCurrency ?? 'VND';

    let budget;
    if (existing) {
      budget = await this.prisma.budget.update({
        where: { id: existing.id },
        data: {
          limitAmount: targetAmount,
          currency,
          notifyAt80: dto.notifyAt80 !== undefined ? dto.notifyAt80 : existing.notifyAt80,
          notifyAt100: dto.notifyAt100 !== undefined ? dto.notifyAt100 : existing.notifyAt100,
        },
        include: { category: true },
      });
    } else {
      budget = await this.prisma.budget.create({
        data: {
          userId,
          categoryId: dto.categoryId,
          limitAmount: targetAmount,
          currency,
          month: dto.month,
          year: dto.year,
          notifyAt80: dto.notifyAt80 !== undefined ? dto.notifyAt80 : true,
          notifyAt100: dto.notifyAt100 !== undefined ? dto.notifyAt100 : true,
        },
        include: { category: true },
      });
    }

    const startOfMonth = new Date(dto.year, dto.month - 1, 1);
    const endOfMonth = new Date(dto.year, dto.month, 0, 23, 59, 59, 999);
    const { spent, missingRates } = await this.calculateSpent(userId, budget, startOfMonth, endOfMonth);
    return { success: true, data: this.serialize(budget, spent, missingRates) };
  }

  async remove(userId: string, id: string) {
    const existing = await this.prisma.budget.findFirst({
      where: { id, userId },
    });

    if (!existing) {
      throw new NotFoundException('Ngân sách không tồn tại');
    }

    await this.prisma.budget.delete({ where: { id } });

    return { success: true, message: 'Đã xóa ngân sách thành công' };
  }
}
