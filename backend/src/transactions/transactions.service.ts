import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CreateTransactionDto } from './dto/create-transaction.dto';
import { UpdateTransactionDto } from './dto/update-transaction.dto';
import { Prisma, TransactionType } from '@prisma/client';
import { serializeWallet } from '../common/utils/serialize';
import { TransactionQueryDto } from './dto/transaction-query.dto';
import { transactionQuery } from './transaction-query';
import { ExchangeRatesService } from '../exchange-rates/exchange-rates.service';
import { roundCurrency } from '../common/utils/currencies';
import { validateOwnedTagIds } from '../tags/tag-ownership';

const transactionInclude = (userId: string) =>
  ({
    wallet: true,
    category: true,
    destinationWallet: true,
    tags: { where: { tag: { userId } }, include: { tag: true } },
    recurringExecution: { select: { id: true } },
    splitBill: { select: { id: true } },
    splitShare: { select: { id: true } },
  }) as const;

@Injectable()
export class TransactionsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly exchangeRates: ExchangeRatesService,
  ) {}

  private tagRelationUpdate(tagIds?: string[]) {
    return tagIds === undefined
      ? undefined
      : {
          deleteMany: {},
          create: tagIds.map((tagId) => ({ tag: { connect: { id: tagId } } })),
        };
  }

  private async lockTransaction(
    tx: Prisma.TransactionClient,
    userId: string,
    id: string,
  ) {
    await tx.$queryRaw`SELECT "id" FROM "transactions" WHERE "id" = ${id} AND "userId" = ${userId} FOR UPDATE`;
    return tx.transaction.findFirst({
      where: { id, userId },
      include: transactionInclude(userId),
    });
  }

  private ensureEditable(transaction: any) {
    if (
      transaction.recurringExecution ||
      transaction.splitBill ||
      transaction.splitShare ||
      transaction.note?.startsWith('[Chia hóa đơn]')
    ) {
      throw new ConflictException(
        'Giao dịch này được liên kết với lịch định kỳ hoặc chia hóa đơn; hãy chỉnh sửa từ tính năng liên quan.',
      );
    }
  }

  private async applyWalletDeltas(
    tx: Prisma.TransactionClient,
    userId: string,
    deltas: Map<string, number>,
    currencies?: Map<string, string>,
  ) {
    for (const [walletId, rawDelta] of [...deltas.entries()].sort(
      ([left], [right]) => left.localeCompare(right),
    )) {
      const delta = currencies
        ? roundCurrency(rawDelta, currencies.get(walletId) ?? 'VND')
        : rawDelta;
      if (delta === 0) continue;
      const changed = await tx.wallet.updateMany({
        where: {
          id: walletId,
          userId,
          ...(currencies ? { currency: currencies.get(walletId) } : {}),
          ...(delta < 0 ? { balance: { gte: -delta } } : {}),
        },
        data: { balance: { increment: delta } },
      });
      if (changed.count !== 1) {
        if (delta < 0)
          throw new BadRequestException(
            'Số dư trong ví không đủ để sửa giao dịch',
          );
        throw new NotFoundException(
          'Ví không tồn tại hoặc không thuộc về người dùng',
        );
      }
    }
  }

  private serialize(t: any) {
    if (!t) return t;
    return {
      ...t,
      amount: Number(t.amount),
      transferFee: Number(t.transferFee ?? 0),
      destinationAmount:
        t.destinationAmount == null ? null : Number(t.destinationAmount),
      exchangeRate: t.exchangeRate == null ? null : Number(t.exchangeRate),
      wallet: t.wallet ? serializeWallet(t.wallet) : undefined,
      destinationWallet: t.destinationWallet
        ? serializeWallet(t.destinationWallet)
        : undefined,
      tags: t.tags ? t.tags.map((tt: any) => tt.tag || tt) : [],
    };
  }

  async findAll(userId: string, query: TransactionQueryDto) {
    await validateOwnedTagIds(this.prisma, userId, query.tagIds);
    const { where, orderBy } = transactionQuery(userId, query);
    const transactions = await this.prisma.transaction.findMany({
      where,
      include: transactionInclude(userId),
      orderBy,
      take: query.limit,
    });

    return {
      success: true,
      data: transactions.map((t) => this.serialize(t)),
    };
  }

  async findOne(userId: string, id: string) {
    const transaction = await this.prisma.transaction.findFirst({
      where: { id, userId },
      include: transactionInclude(userId),
    });

    if (!transaction) {
      throw new NotFoundException('Giao dịch không tồn tại');
    }

    return { success: true, data: this.serialize(transaction) };
  }

  async create(userId: string, dto: CreateTransactionDto) {
    const wallet = await this.prisma.wallet.findFirst({
      where: { id: dto.walletId, userId },
    });
    if (!wallet) {
      throw new NotFoundException('Ví không tồn tại');
    }

    const txType = (dto.type as TransactionType) || TransactionType.EXPENSE;
    if (txType === TransactionType.TRANSFER) {
      throw new BadRequestException(
        'Hãy dùng endpoint chuyển ví để lưu tỷ giá, phí và bảo đảm số dư chính xác',
      );
    }
    await this.validateCategory(userId, dto.categoryId, txType);
    await validateOwnedTagIds(this.prisma, userId, dto.tagIds);

    if (
      txType === TransactionType.EXPENSE &&
      Number(wallet.balance) < dto.amount
    ) {
      throw new BadRequestException(
        'Số dư trong ví không đủ để thực hiện chi tiêu',
      );
    }

    const transactionDate = dto.transactionDate
      ? new Date(dto.transactionDate)
      : new Date();

    const tagsCreate =
      dto.tagIds && dto.tagIds.length > 0
        ? {
            create: dto.tagIds.map((tagId) => ({ tagId })),
          }
        : undefined;

    const balanceChange =
      txType === TransactionType.EXPENSE ? -dto.amount : dto.amount;

    const { transaction, updatedWallet } = await this.prisma.$transaction(
      async (tx) => {
        const transaction = await tx.transaction.create({
          data: {
            id: dto.id || undefined,
            userId,
            walletId: dto.walletId,
            categoryId: dto.categoryId || null,
            destinationWalletId: null,
            amount: dto.amount,
            destinationAmount: null,
            type: txType,
            transactionDate,
            note: dto.note || '',
            tags: tagsCreate,
          },
          include: transactionInclude(userId),
        });

        const updatedWallet = await tx.wallet.update({
          where: { id: wallet.id },
          data: { balance: { increment: balanceChange } },
        });

        return { transaction, updatedWallet };
      },
    );

    // Check Budget Alert
    let budgetAlert = {
      has_warning: false,
      budget_percentage: 0,
      message: '',
    };

    if (txType === TransactionType.EXPENSE && dto.categoryId) {
      const month = transactionDate.getMonth() + 1;
      const year = transactionDate.getFullYear();
      const selectedCategory = await this.prisma.category.findUnique({
        where: { id: dto.categoryId },
        select: { id: true, parentId: true },
      });
      const budgetCategoryId = selectedCategory?.parentId ?? dto.categoryId;
      const childCategories = await this.prisma.category.findMany({
        where: { parentId: budgetCategoryId, isArchived: false },
        select: { id: true },
      });
      const budgetCategoryIds = [
        budgetCategoryId,
        ...childCategories.map((item) => item.id),
      ];

      const parentBudget = await this.prisma.budget.findFirst({
        where: {
          userId,
          categoryId: budgetCategoryId,
          month,
          year,
        },
        include: { category: true },
      });
      const childBudget =
        parentBudget || !selectedCategory?.parentId
          ? null
          : await this.prisma.budget.findFirst({
              where: { userId, categoryId: dto.categoryId, month, year },
              include: { category: true },
            });
      const budget = parentBudget ?? childBudget;
      const spentCategoryIds = parentBudget
        ? budgetCategoryIds
        : [dto.categoryId];

      if (budget) {
        const startOfMonth = new Date(year, month - 1, 1);
        const endOfMonth = new Date(year, month, 0, 23, 59, 59, 999);

        const budgetTransactions = await this.prisma.transaction.findMany({
          where: {
            userId,
            categoryId: { in: spentCategoryIds },
            type: TransactionType.EXPENSE,
            transactionDate: {
              gte: startOfMonth,
              lte: endOfMonth,
            },
          },
          include: { wallet: { select: { currency: true } } },
        });

        const budgetCurrency = budget.currency || wallet.currency;
        let currentSpent = 0;
        let ratesComplete = true;
        for (const budgetTransaction of budgetTransactions) {
          const quote = await this.exchangeRates.quote(
            Number(budgetTransaction.amount),
            budgetTransaction.wallet.currency,
            budgetCurrency,
            budgetTransaction.transactionDate,
          );
          if (!quote) {
            ratesComplete = false;
            break;
          }
          currentSpent += quote.result;
        }
        const limit = Number(budget.limitAmount);
        const percentage =
          ratesComplete && limit > 0
            ? Math.round((currentSpent / limit) * 10000) / 100
            : 0;

        if (!ratesComplete) {
          budgetAlert = {
            has_warning: true,
            budget_percentage: 0,
            message: `Không thể tính đầy đủ ngân sách ${budgetCurrency} vì thiếu tỷ giá lịch sử.`,
          };
        } else if (percentage >= 100) {
          budgetAlert = {
            has_warning: true,
            budget_percentage: percentage,
            message: `⚠️ CẢNH BÁO ĐỎ: Chi tiêu danh mục "${budget.category?.name || 'Ngân sách'}" đã ĐẠT ${percentage}% (vượt hạn mức)!`,
          };
        } else if (percentage >= 80) {
          budgetAlert = {
            has_warning: true,
            budget_percentage: percentage,
            message: `⚡ CẢNH BÁO VÀNG: Chi tiêu danh mục "${budget.category?.name || 'Ngân sách'}" đã chạm ${percentage}% hạn mức tháng!`,
          };
        }
      }
    }

    return {
      success: true,
      data: {
        transaction: this.serialize(transaction),
        updatedWalletBalance: Number(updatedWallet.balance),
        budgetAlert,
      },
    };
  }

  async update(userId: string, id: string, dto: UpdateTransactionDto) {
    await validateOwnedTagIds(this.prisma, userId, dto.tagIds);
    const updated = await this.prisma.$transaction(async (tx) => {
      const existing = await this.lockTransaction(tx, userId, id);
      if (!existing) throw new NotFoundException('Giao dịch không tồn tại');
      this.ensureEditable(existing);

      if (existing.type === TransactionType.TRANSFER) {
        return this.updateTransfer(tx, userId, id, dto, existing);
      }

      const oldAmount = Number(existing.amount);
      const newType = (dto.type ?? existing.type) as TransactionType;
      const newAmountInput = dto.amount ?? oldAmount;
      if (
        newType !== TransactionType.EXPENSE &&
        newType !== TransactionType.INCOME
      ) {
        throw new BadRequestException('Loại giao dịch không hợp lệ');
      }
      if (!Number.isFinite(newAmountInput) || newAmountInput <= 0) {
        throw new BadRequestException('Số tiền phải lớn hơn 0');
      }
      const categoryId =
        dto.categoryId !== undefined ? dto.categoryId : existing.categoryId;
      if (dto.categoryId !== undefined || dto.type !== undefined) {
        await this.validateCategory(userId, categoryId, newType, tx);
      }

      const walletId = dto.walletId ?? existing.walletId;
      const wallet = await tx.wallet.findFirst({
        where: { id: walletId, userId },
      });
      if (!wallet)
        throw new NotFoundException(
          'Ví không tồn tại hoặc không thuộc về người dùng',
        );
      const newAmount = roundCurrency(newAmountInput, wallet.currency);

      const deltas = new Map<string, number>();
      const oldEffect =
        existing.type === TransactionType.EXPENSE ? -oldAmount : oldAmount;
      const newEffect =
        newType === TransactionType.EXPENSE ? -newAmount : newAmount;
      deltas.set(existing.walletId, -oldEffect);
      deltas.set(walletId, (deltas.get(walletId) ?? 0) + newEffect);
      await this.applyWalletDeltas(tx, userId, deltas);

      return tx.transaction.update({
        where: { id },
        data: {
          walletId,
          categoryId,
          amount: newAmount,
          type: newType,
          transactionDate: dto.transactionDate
            ? new Date(dto.transactionDate)
            : existing.transactionDate,
          note: dto.note !== undefined ? dto.note : existing.note,
          tags: this.tagRelationUpdate(dto.tagIds),
        },
        include: transactionInclude(userId),
      });
    });
    return { success: true, data: this.serialize(updated) };
  }

  async remove(userId: string, id: string) {
    await this.prisma.$transaction(async (tx) => {
      const existing = await this.lockTransaction(tx, userId, id);
      if (!existing) throw new NotFoundException('Giao dịch không tồn tại');
      this.ensureEditable(existing);

      const amount = Number(existing.amount);
      const deltas = new Map<string, number>();
      if (existing.type === TransactionType.EXPENSE) {
        deltas.set(existing.walletId, amount);
      } else if (existing.type === TransactionType.INCOME) {
        deltas.set(existing.walletId, -amount);
      } else {
        if (!existing.destinationWalletId) {
          throw new BadRequestException('Giao dịch chuyển tiền thiếu ví nhận');
        }
        deltas.set(
          existing.walletId,
          amount + Number(existing.transferFee ?? 0),
        );
        deltas.set(
          existing.destinationWalletId,
          -Number(existing.destinationAmount ?? amount),
        );
      }
      await this.applyWalletDeltas(tx, userId, deltas);
      await tx.transaction.delete({ where: { id } });
    });
    return { success: true, message: 'Đã xóa giao dịch và khôi phục số dư ví' };
  }

  private async updateTransfer(
    tx: Prisma.TransactionClient,
    userId: string,
    id: string,
    dto: UpdateTransactionDto,
    existing: any,
  ) {
    if (dto.type && dto.type !== TransactionType.TRANSFER) {
      throw new BadRequestException(
        'Không thể đổi giao dịch chuyển khoản thành thu/chi',
      );
    }
    const sourceId = dto.walletId ?? existing.walletId;
    const destinationId =
      dto.destinationWalletId ?? existing.destinationWalletId;
    if (!destinationId || sourceId === destinationId) {
      throw new BadRequestException('Ví nguồn và ví đích phải khác nhau');
    }
    const [source, destination, oldSource, oldDestination] = await Promise.all([
      tx.wallet.findFirst({ where: { id: sourceId, userId } }),
      tx.wallet.findFirst({ where: { id: destinationId, userId } }),
      tx.wallet.findFirst({ where: { id: existing.walletId, userId } }),
      existing.destinationWalletId
        ? tx.wallet.findFirst({
            where: { id: existing.destinationWalletId, userId },
          })
        : Promise.resolve(null),
    ]);
    if (
      !source ||
      !destination ||
      !oldSource ||
      (existing.destinationWalletId && !oldDestination)
    ) {
      throw new NotFoundException('Một trong các ví chuyển không hợp lệ');
    }

    const amount = roundCurrency(
      dto.amount ?? Number(existing.amount),
      source.currency,
    );
    if (!Number.isFinite(amount) || amount <= 0) {
      throw new BadRequestException('Số tiền chuyển phải lớn hơn 0');
    }
    let previousFee = Number(existing.transferFee ?? 0);
    if (
      sourceId !== existing.walletId &&
      dto.transferFee === undefined &&
      oldSource.currency !== source.currency &&
      previousFee > 0
    ) {
      const feeQuote = await this.exchangeRates.quote(
        previousFee,
        oldSource.currency,
        source.currency,
        dto.transactionDate
          ? new Date(dto.transactionDate)
          : existing.transactionDate,
      );
      if (!feeQuote) {
        throw new BadRequestException(
          `Chưa có tỷ giá phí ${oldSource.currency} -> ${source.currency}; hãy nhập phí theo tiền tệ ví mới`,
        );
      }
      previousFee = feeQuote.result;
    }
    const fee = roundCurrency(dto.transferFee ?? previousFee, source.currency);
    if (!Number.isFinite(fee) || fee < 0) {
      throw new BadRequestException('Phí chuyển khoản không được âm');
    }
    const transferDate = dto.transactionDate
      ? new Date(dto.transactionDate)
      : existing.transactionDate;
    const conversionChanged =
      amount !== Number(existing.amount) ||
      sourceId !== existing.walletId ||
      destinationId !== existing.destinationWalletId ||
      transferDate.getTime() !== new Date(existing.transactionDate).getTime();

    let destinationAmount = Number(
      existing.destinationAmount ?? existing.amount,
    );
    let exchangeRate = existing.exchangeRate
      ? Number(existing.exchangeRate)
      : 1;
    let exchangeRateEffectiveDate =
      existing.exchangeRateEffectiveDate ?? transferDate;
    if (conversionChanged) {
      const quote = await this.exchangeRates.quote(
        amount,
        source.currency,
        destination.currency,
        transferDate,
      );
      if (!quote) {
        throw new BadRequestException(
          `Chưa có tỷ giá ${source.currency} -> ${destination.currency}`,
        );
      }
      destinationAmount = quote.result;
      exchangeRate = quote.rate;
      exchangeRateEffectiveDate = quote.effectiveDate;
    }

    const oldDebit =
      Number(existing.amount) + Number(existing.transferFee ?? 0);
    const newDebit = roundCurrency(amount + fee, source.currency);
    const oldCredit = Number(existing.destinationAmount ?? existing.amount);
    const deltas = new Map<string, number>();
    deltas.set(
      existing.walletId,
      (deltas.get(existing.walletId) ?? 0) + oldDebit,
    );
    deltas.set(sourceId, (deltas.get(sourceId) ?? 0) - newDebit);
    if (existing.destinationWalletId) {
      deltas.set(
        existing.destinationWalletId,
        (deltas.get(existing.destinationWalletId) ?? 0) - oldCredit,
      );
    }
    deltas.set(
      destinationId,
      (deltas.get(destinationId) ?? 0) + destinationAmount,
    );
    const walletCurrencies = new Map([
      [source.id, source.currency],
      [destination.id, destination.currency],
      [oldSource.id, oldSource.currency],
      ...(oldDestination
        ? [[oldDestination.id, oldDestination.currency] as [string, string]]
        : []),
    ]);

    await this.applyWalletDeltas(tx, userId, deltas, walletCurrencies);
    return tx.transaction.update({
      where: { id },
      data: {
        walletId: sourceId,
        destinationWalletId: destinationId,
        amount,
        transferFee: fee,
        destinationAmount,
        exchangeRate,
        exchangeRateEffectiveDate,
        transactionDate: transferDate,
        note: dto.note !== undefined ? dto.note : existing.note,
        tags: this.tagRelationUpdate(dto.tagIds),
      },
      include: transactionInclude(userId),
    });
  }

  private async validateCategory(
    userId: string,
    categoryId: string | null | undefined,
    transactionType: TransactionType,
    client: Prisma.TransactionClient | PrismaService = this.prisma,
  ) {
    if (!categoryId) return;
    if (transactionType === TransactionType.TRANSFER) {
      throw new BadRequestException(
        'Giao dịch chuyển khoản không dùng danh mục thu/chi',
      );
    }
    const category = await client.category.findFirst({
      where: {
        id: categoryId,
        OR: [{ userId }, { userId: null }],
        isArchived: false,
      },
      select: { id: true, type: true },
    });
    if (!category)
      throw new NotFoundException('Danh mục không tồn tại hoặc đã lưu trữ');
    if (category.type !== transactionType) {
      throw new BadRequestException(
        'Loại danh mục không khớp với loại giao dịch',
      );
    }
  }
}
