import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CreateWalletDto } from './dto/create-wallet.dto';
import { UpdateWalletDto } from './dto/update-wallet.dto';
import { TransferWalletDto } from './dto/transfer-wallet.dto';
import { Wallet, WalletType, TransactionType, Prisma } from '@prisma/client';
import { serializeWallet } from '../common/utils/serialize';
import { convertAmount, ExchangeRatesService } from '../exchange-rates/exchange-rates.service';
import { roundCurrency } from '../common/utils/currencies';
import { validateOwnedTagIds } from '../tags/tag-ownership';

@Injectable()
export class WalletsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly exchangeRates: ExchangeRatesService,
  ) {}

  async findAll(userId: string) {
    // Wallet balances and outstanding principal must describe the same snapshot.
    const { wallets, user, goals, debts } = await this.prisma.$transaction(
      async (tx) => {
        const wallets = await tx.wallet.findMany({
          where: { userId },
          orderBy: { createdAt: 'asc' },
        });
        const user = await tx.user.findUnique({
          where: { id: userId },
          select: { baseCurrency: true },
        });
        const goals = await tx.savingsGoal.findMany({
          where: { userId },
          select: { currentAmount: true, currency: true },
        });
        const debts = await tx.debtLoan.findMany({
          where: { userId, remainingAmount: { gt: 0 } },
          select: { remainingAmount: true, currency: true, type: true },
        });
        return { wallets, user, goals, debts };
      },
      { isolationLevel: Prisma.TransactionIsolationLevel.RepeatableRead },
    );

    const serialized = wallets.map(serializeWallet);

    const baseCurrency = user?.baseCurrency || 'VND';
    const counted = serialized.filter((w) => !w.isExcludedFromTotal);
    const assets = [
      ...counted,
      ...debts.map((debt) => ({
        balance:
          Number(debt.remainingAmount) * (debt.type === 'BORROWED' ? -1 : 1),
        currency: debt.currency,
      })),
      ...goals
        .filter((goal) => Number(goal.currentAmount) !== 0)
        .map((goal) => ({
          balance: Number(goal.currentAmount),
          currency: goal.currency,
        })),
    ];
    const rates = await this.exchangeRates.loadLookup([
      baseCurrency,
      ...assets.map((w) => w.currency),
    ]);

    let netWorth = 0;
    const missingRates: string[] = [];
    for (const w of assets) {
      const converted = convertAmount(
        w.balance,
        w.currency,
        baseCurrency,
        rates,
      );
      if (converted === null) {
        if (!missingRates.includes(w.currency)) missingRates.push(w.currency);
      } else {
        netWorth += converted;
      }
    }

    const roundedNetWorth = roundCurrency(netWorth, baseCurrency);
    return {
      success: true,
      data: serialized,
      netWorth: missingRates.length ? null : roundedNetWorth,
      partialNetWorth: roundedNetWorth,
      isComplete: missingRates.length === 0,
      baseCurrency,
      missingRates,
    };
  }

  async findOne(userId: string, id: string) {
    const wallet = await this.prisma.wallet.findFirst({
      where: { id, userId },
    });

    if (!wallet) {
      throw new NotFoundException('Ví không tồn tại hoặc không thuộc về người dùng');
    }

    return {
      success: true,
      data: serializeWallet(wallet),
    };
  }

  async create(userId: string, dto: CreateWalletDto) {
    const wallet = await this.prisma.wallet.create({
      data: {
        userId,
        name: dto.name,
        type: (dto.type as WalletType) || WalletType.CASH,
        balance: dto.balance !== undefined ? dto.balance : 0,
        currency: dto.currency || 'VND',
        isExcludedFromTotal: dto.isExcludedFromTotal || false,
      },
    });

    return {
      success: true,
      data: serializeWallet(wallet),
    };
  }

  async update(userId: string, id: string, dto: UpdateWalletDto) {
    return this.prisma.$transaction(async (tx) => {
      // Lock before checking history so a simultaneous origination or repayment
      // cannot commit between the currency check and the wallet update.
      const rows = await tx.$queryRaw<
        Wallet[]
      >`SELECT * FROM wallets WHERE id = ${id} AND "userId" = ${userId} FOR UPDATE`;
      const wallet = rows[0];
      if (!wallet)
        throw new NotFoundException(
          'Ví không tồn tại hoặc không thuộc về người dùng',
        );

      let balance = dto.balance;
      if (dto.currency && dto.currency !== wallet.currency) {
        const historyCount = await tx.transaction.count({
          where: {
            userId,
            OR: [{ walletId: id }, { destinationWalletId: id }],
          },
        });
        const debtHistory = await tx.debtPayment.count({
          where: { walletId: id },
        });
        const originHistory = await tx.debtLoan.count({
          where: { initialWalletId: id },
        });
        const contributions = await tx.savingsGoalContribution.count({
          where: { walletId: id },
        });
        const schedules = await tx.recurringTransaction.count({ where: { walletId: id } });
        if (
          historyCount > 0 ||
          debtHistory > 0 ||
          originHistory > 0 ||
          contributions > 0 || schedules > 0
        ) {
          throw new BadRequestException(
            'Không thể đổi tiền tệ của ví đã có giao dịch; hãy tạo ví mới để giữ nguyên lịch sử',
          );
        }
        if (balance === undefined) {
          const quote = await this.exchangeRates.quote(
            Number(wallet.balance),
            wallet.currency,
            dto.currency,
          );
          if (!quote) {
            throw new BadRequestException(
              `Chưa có tỷ giá ${wallet.currency} -> ${dto.currency}`,
            );
          }
          balance = quote.result;
        }
      }

      const updated = await tx.wallet.update({
        where: { id },
        data: {
          name: dto.name,
          type: dto.type ? (dto.type as WalletType) : undefined,
          balance,
          currency: dto.currency,
          isExcludedFromTotal: dto.isExcludedFromTotal,
        },
      });

      return {
        success: true,
        data: serializeWallet(updated),
      };
    });
  }

  async remove(userId: string, id: string) {
    await this.findOne(userId, id);
    if (await this.prisma.recurringTransaction.count({ where: { walletId: id } })) {
      throw new BadRequestException('Ví đang được dùng bởi lịch giao dịch; hãy chuyển lịch sang ví khác trước');
    }
    const [payments, originations] = await Promise.all([
      this.prisma.debtPayment.count({ where: { walletId: id } }),
      this.prisma.debtLoan.count({ where: { initialWalletId: id } }),
    ]);
    if (payments > 0 || originations > 0) {
      throw new BadRequestException(
        'Ví đã có lịch sử đóng góp hoặc khoản nợ; hãy giữ ví để bảo toàn lịch sử',
      );
    }

    try {
      await this.prisma.wallet.delete({ where: { id } });
    } catch (error) {
      if (
        ['P2003', 'P2014'].includes((error as { code?: string }).code ?? '')
      ) {
        throw new BadRequestException(
          'Ví đã có lịch sử đóng góp hoặc khoản nợ; hãy giữ ví để bảo toàn lịch sử',
        );
      }
      throw error;
    }

    return { success: true, message: 'Đã xóa ví thành công' };
  }

  async transfer(userId: string, dto: TransferWalletDto) {
    const fromId = dto.sourceWalletId || dto.fromWalletId;
    const toId = dto.destinationWalletId || dto.toWalletId;

    if (!fromId || !toId) {
      throw new BadRequestException('Vui lòng chỉ định ví nguồn và ví đích');
    }
    if (!dto.requestId) throw new BadRequestException('Thiếu mã yêu cầu chuyển khoản');
    await validateOwnedTagIds(this.prisma, userId, dto.tagIds);

    const previous = await this.prisma.transaction.findUnique({
      where: { transferRequestId: dto.requestId },
      include: { tags: { where: { tag: { userId } }, select: { tagId: true } } },
    });
    if (previous) return this.replayTransfer(userId, dto, fromId, toId, previous);

    if (fromId === toId) {
      throw new BadRequestException('Ví chuyển và ví nhận phải khác nhau');
    }

    const fromWallet = await this.prisma.wallet.findFirst({
      where: { id: fromId, userId },
    });
    const toWallet = await this.prisma.wallet.findFirst({
      where: { id: toId, userId },
    });

    if (!fromWallet || !toWallet) {
      throw new NotFoundException('Một trong các ví chuyển không hợp lệ');
    }

    const transferDate = dto.transferDate ? new Date(dto.transferDate) : new Date();
    const sourceAmount = roundCurrency(dto.amount, fromWallet.currency);
    const transferFee = roundCurrency(dto.transferFee || 0, fromWallet.currency);
    const totalDebit = roundCurrency(sourceAmount + transferFee, fromWallet.currency);
    const quote = await this.exchangeRates.quote(
      sourceAmount,
      fromWallet.currency,
      toWallet.currency,
      transferDate,
    );
    if (!quote) {
      throw new BadRequestException(
        `Chưa có tỷ giá ${fromWallet.currency} -> ${toWallet.currency}`,
      );
    }
    const creditAmount = quote.result;
    let result: any;
    try {
      result = await this.prisma.$transaction(async (tx) => {
      const debit = await tx.wallet.updateMany({
        where: { id: fromWallet.id, userId, currency: fromWallet.currency, balance: { gte: totalDebit } },
        data: { balance: { decrement: totalDebit } },
      });
      if (debit.count !== 1) {
        throw new BadRequestException('Số dư trong ví không đủ để thực hiện chuyển khoản');
      }
      const credit = await tx.wallet.updateMany({
        where: { id: toWallet.id, userId, currency: toWallet.currency },
        data: { balance: { increment: creditAmount } },
      });
      if (credit.count !== 1) throw new ConflictException('Tiền tệ của ví đích vừa thay đổi; hãy thử lại');
      const transaction = await tx.transaction.create({
        data: {
          userId,
          walletId: fromWallet.id,
          destinationWalletId: toWallet.id,
          type: TransactionType.TRANSFER,
          amount: sourceAmount,
          transferFee,
          destinationAmount: creditAmount,
          exchangeRate: quote.rate,
          exchangeRateEffectiveDate: quote.effectiveDate,
          transferRequestId: dto.requestId,
          transactionDate: transferDate,
          note: dto.note || `Chuyển từ ${fromWallet.name} sang ${toWallet.name}`,
          tags: dto.tagIds?.length
            ? { create: dto.tagIds.map((tagId) => ({ tagId })) }
            : undefined,
        },
      });
      const [updatedFrom, updatedTo] = await Promise.all([
        tx.wallet.findUnique({ where: { id: fromWallet.id } }),
        tx.wallet.findUnique({ where: { id: toWallet.id } }),
      ]);
        return { updatedFrom, updatedTo, transaction };
      });
    } catch (error) {
      if ((error as { code?: string })?.code === 'P2002') {
        const replay = await this.prisma.transaction.findUnique({
          where: { transferRequestId: dto.requestId },
          include: { tags: { where: { tag: { userId } }, select: { tagId: true } } },
        });
        if (replay) return this.replayTransfer(userId, dto, fromId, toId, replay);
      }
      throw error;
    }
    const { updatedFrom, updatedTo, transaction } = result;

    return {
      success: true,
      message: 'Chuyển tiền giữa các ví thành công',
      data: {
        transactionId: transaction.id,
        fromWalletNewBalance: Number(updatedFrom.balance),
        toWalletNewBalance: Number(updatedTo.balance),
        sourceAmount,
        transferFee,
        destinationAmount: creditAmount,
        exchangeRate: quote.rate,
        exchangeRateEffectiveDate: quote.effectiveDate,
        sourceCurrency: fromWallet.currency,
        destinationCurrency: toWallet.currency,
      },
    };
  }

  private async replayTransfer(
    userId: string,
    dto: TransferWalletDto,
    fromId: string,
    toId: string,
    previous: any,
  ) {
    const [from, to] = await Promise.all([
      this.prisma.wallet.findFirst({ where: { id: fromId, userId } }),
      this.prisma.wallet.findFirst({ where: { id: toId, userId } }),
    ]);
    if (!from || !to) throw new NotFoundException('Một trong các ví chuyển không hợp lệ');
    const expectedNote = dto.note || `Chuyển từ ${from.name} sang ${to.name}`;
    const expectedTags = [...(dto.tagIds ?? [])].sort();
    const savedTags = ((previous.tags ?? []) as { tagId: string }[])
      .map((link) => link.tagId)
      .sort();
    const sameRequest = previous.userId === userId &&
      previous.walletId === fromId &&
      previous.destinationWalletId === toId &&
      Number(previous.amount) === roundCurrency(dto.amount, from.currency) &&
      Number(previous.transferFee ?? 0) === roundCurrency(dto.transferFee || 0, from.currency) &&
      JSON.stringify(savedTags) === JSON.stringify(expectedTags) &&
      (!dto.transferDate || new Date(previous.transactionDate).getTime() === new Date(dto.transferDate).getTime()) &&
      previous.note === expectedNote;
    if (!sameRequest) throw new ConflictException('Mã yêu cầu đã được dùng cho giao dịch khác');
    return {
      success: true,
      message: 'Chuyển tiền giữa các ví thành công',
      data: {
        transactionId: previous.id,
        fromWalletNewBalance: Number(from.balance),
        toWalletNewBalance: Number(to.balance),
        sourceAmount: Number(previous.amount),
        transferFee: Number(previous.transferFee ?? 0),
        destinationAmount: Number(previous.destinationAmount ?? previous.amount),
        exchangeRate: previous.exchangeRate ? Number(previous.exchangeRate) : 1,
        exchangeRateEffectiveDate: previous.exchangeRateEffectiveDate ?? previous.transactionDate,
        sourceCurrency: from.currency,
        destinationCurrency: to.currency,
        replayed: true,
      },
    };
  }
}
