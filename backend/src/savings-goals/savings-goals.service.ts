import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  GoalStatus,
  Prisma,
  SavingsGoal,
  SavingsGoalContribution,
} from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { roundCurrency } from '../common/utils/currencies';
import { CreateSavingsGoalDto } from './dto/create-savings-goal.dto';
import { UpdateSavingsGoalDto } from './dto/update-savings-goal.dto';
import { DepositSavingsGoalDto } from './dto/deposit-savings-goal.dto';

const contributionOrder = [
  { contributionDate: 'desc' as const },
  { id: 'desc' as const },
];
const walletSummary = { select: { id: true, name: true } };

@Injectable()
export class SavingsGoalsService {
  constructor(private readonly prisma: PrismaService) {}

  private serialize(goal: SavingsGoal) {
    const target = Number(goal.targetAmount);
    const current = Number(goal.currentAmount);
    return {
      ...goal,
      targetAmount: target,
      currentAmount: current,
      progressPercentage:
        target > 0
          ? Math.min(100, Math.round((current / target) * 10000) / 100)
          : 0,
      remainingAmount: roundCurrency(
        Math.max(0, target - current),
        goal.currency,
      ),
    };
  }

  private contribution(row: SavingsGoalContribution) {
    return { ...row, amount: Number(row.amount) };
  }

  // Lock the owned goal before any mutation so deposits, edits and deletion agree.
  private async lockGoal(
    tx: Prisma.TransactionClient,
    userId: string,
    id: string,
  ) {
    const rows = await tx.$queryRaw<SavingsGoal[]>`
      SELECT * FROM savings_goals WHERE id = ${id} AND "userId" = ${userId} FOR UPDATE
    `;
    if (!rows.length)
      throw new NotFoundException('Mục tiêu tiết kiệm không tồn tại');
    return rows[0];
  }

  private validateAmount(amount: number, currency: string, allowZero = false) {
    if (
      !Number.isFinite(amount) ||
      amount < (allowZero ? 0 : 0.01) ||
      amount > 999999999999 ||
      roundCurrency(amount, currency) !== amount
    ) {
      throw new BadRequestException(
        'Số tiền không hợp lệ theo tiền tệ của mục tiêu',
      );
    }
  }

  async findAll(userId: string) {
    const goals = await this.prisma.savingsGoal.findMany({
      where: { userId },
      include: { _count: { select: { contributions: true } } },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
    });
    return {
      success: true,
      data: goals.map((g) => ({
        ...this.serialize(g),
        contributionCount: g._count.contributions,
      })),
    };
  }

  async findOne(userId: string, id: string) {
    // Keep the balance and history in one snapshot during concurrent deposits.
    const goal = await this.prisma.$transaction(
      (tx) =>
        tx.savingsGoal.findFirst({
          where: { id, userId },
          include: {
            contributions: {
              include: { wallet: walletSummary },
              orderBy: contributionOrder,
            },
          },
        }),
      { isolationLevel: Prisma.TransactionIsolationLevel.RepeatableRead },
    );
    if (!goal) throw new NotFoundException('Mục tiêu tiết kiệm không tồn tại');
    const contributed = goal.contributions.reduce(
      (total, c) => total.plus(c.amount),
      new Prisma.Decimal(0),
    );
    return {
      success: true,
      data: {
        ...this.serialize(goal),
        openingAmount: Number(goal.currentAmount.minus(contributed)),
        contributions: goal.contributions.map((c) => this.contribution(c)),
      },
    };
  }

  async create(userId: string, dto: CreateSavingsGoalDto) {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      select: { baseCurrency: true },
    });
    const currency = dto.currency ?? user?.baseCurrency ?? 'VND';
    this.validateAmount(dto.targetAmount, currency);
    this.validateAmount(dto.currentAmount ?? 0, currency, true);
    const goal = await this.prisma.savingsGoal.create({
      data: {
        userId,
        name: dto.name,
        currency,
        targetAmount: dto.targetAmount,
        currentAmount: dto.currentAmount ?? 0,
        targetDate: dto.targetDate ? new Date(dto.targetDate) : null,
        status:
          (dto.currentAmount ?? 0) >= dto.targetAmount
            ? GoalStatus.ACHIEVED
            : GoalStatus.IN_PROGRESS,
      },
    });
    return { success: true, data: this.serialize(goal) };
  }

  async update(userId: string, id: string, dto: UpdateSavingsGoalDto) {
    return this.prisma.$transaction(async (tx) => {
      const goal = await this.lockGoal(tx, userId, id);
      const target = dto.targetAmount ?? Number(goal.targetAmount);
      this.validateAmount(target, goal.currency);
      const achieved = goal.currentAmount.gte(target);
      if (dto.status === GoalStatus.ACHIEVED && !achieved) {
        throw new BadRequestException(
          'Chưa tích lũy đủ số tiền để hoàn thành mục tiêu',
        );
      }
      const requested = dto.status ?? goal.status;
      const status =
        requested === GoalStatus.CANCELLED
          ? requested
          : achieved
            ? GoalStatus.ACHIEVED
            : GoalStatus.IN_PROGRESS;
      const updated = await tx.savingsGoal.update({
        where: { id },
        data: {
          name: dto.name,
          targetAmount: dto.targetAmount,
          targetDate:
            dto.targetDate === undefined
              ? undefined
              : dto.targetDate === null
                ? null
                : new Date(dto.targetDate),
          status,
        },
      });
      return { success: true, data: this.serialize(updated) };
    });
  }

  async remove(userId: string, id: string) {
    return this.prisma.$transaction(async (tx) => {
      const goal = await this.lockGoal(tx, userId, id);
      const history = await tx.savingsGoalContribution.count({
        where: { savingsGoalId: id },
      });
      if (!goal.currentAmount.isZero() || history > 0) {
        throw new BadRequestException(
          'Mục tiêu đã có tiền tích lũy; hãy hủy để giữ số dư và lịch sử đóng góp',
        );
      }
      await tx.savingsGoal.delete({ where: { id } });
      return { success: true, message: 'Đã xóa mục tiêu tiết kiệm' };
    });
  }

  private depositResponse(
    goal: SavingsGoal,
    contribution: SavingsGoalContribution,
    balance: Prisma.Decimal,
    replayed = false,
  ) {
    return {
      success: true,
      data: {
        goal: this.serialize(goal),
        contribution: this.contribution(contribution),
        walletNewBalance: Number(balance),
        replayed,
      },
    };
  }

  async deposit(userId: string, id: string, dto: DepositSavingsGoalDto) {
    try {
      return await this.prisma.$transaction(async (tx) => {
        const goal = await this.lockGoal(tx, userId, id);
        const previous = await tx.savingsGoalContribution.findUnique({
          where: { requestId: dto.requestId },
        });
        if (previous) {
          if (
            previous.savingsGoalId !== id ||
            previous.walletId !== dto.walletId ||
            !previous.amount.equals(dto.amount) ||
            (previous.note ?? '') !== (dto.note?.trim() ?? '')
          ) {
            throw new ConflictException(
              'Mã yêu cầu đã được dùng cho đóng góp khác',
            );
          }
          const wallet = await tx.wallet.findFirst({
            where: { id: dto.walletId, userId },
          });
          if (!wallet) throw new NotFoundException('Ví nguồn không tồn tại');
          return this.depositResponse(goal, previous, wallet.balance, true);
        }
        if (goal.status !== GoalStatus.IN_PROGRESS) {
          throw new BadRequestException(
            'Chỉ có thể nạp tiền vào mục tiêu đang thực hiện',
          );
        }
        this.validateAmount(dto.amount, goal.currency);
        const next = goal.currentAmount.plus(dto.amount);
        this.validateAmount(Number(next), goal.currency);
        const wallet = await tx.wallet.findFirst({
          where: { id: dto.walletId, userId },
        });
        if (!wallet) throw new NotFoundException('Ví nguồn không tồn tại');
        if (wallet.currency !== goal.currency) {
          throw new BadRequestException(
            'Ví nguồn phải cùng tiền tệ với mục tiêu',
          );
        }
        // The conditional debit protects against concurrent spending from other goals too.
        const debit = await tx.wallet.updateMany({
          where: {
            id: wallet.id,
            userId,
            currency: goal.currency,
            balance: { gte: dto.amount },
          },
          data: { balance: { decrement: dto.amount } },
        });
        if (debit.count !== 1)
          throw new BadRequestException(
            'Số dư ví không đủ hoặc tiền tệ của ví vừa thay đổi',
          );
        const updated = await tx.savingsGoal.update({
          where: { id },
          data: {
            currentAmount: next,
            status: next.gte(goal.targetAmount)
              ? GoalStatus.ACHIEVED
              : GoalStatus.IN_PROGRESS,
          },
        });
        const contribution = await tx.savingsGoalContribution.create({
          data: {
            savingsGoalId: id,
            walletId: wallet.id,
            amount: dto.amount,
            note: dto.note?.trim() || null,
            requestId: dto.requestId,
          },
        });
        const updatedWallet = await tx.wallet.findUniqueOrThrow({
          where: { id: wallet.id },
        });
        return this.depositResponse(
          updated,
          contribution,
          updatedWallet.balance,
        );
      });
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002') {
        throw new ConflictException(
          'Mã yêu cầu đã được dùng cho đóng góp khác',
        );
      }
      throw error;
    }
  }

  async getContributions(userId: string, id: string) {
    const goal = await this.prisma.savingsGoal.findFirst({
      where: { id, userId },
      select: { id: true },
    });
    if (!goal) throw new NotFoundException('Mục tiêu tiết kiệm không tồn tại');
    const contributions = await this.prisma.savingsGoalContribution.findMany({
      where: { savingsGoalId: id },
      include: { wallet: walletSummary },
      orderBy: contributionOrder,
    });
    return {
      success: true,
      data: contributions.map((c) => this.contribution(c)),
    };
  }
}
