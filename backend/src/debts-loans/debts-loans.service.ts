import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import {
  DebtLoan,
  DebtPayment,
  DebtStatus,
  DebtType,
  Prisma,
} from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { roundCurrency } from '../common/utils/currencies';
import { CreateDebtLoanDto } from './dto/create-debt-loan.dto';
import { UpdateDebtLoanDto } from './dto/update-debt-loan.dto';
import { CreateDebtPaymentDto } from './dto/create-debt-payment.dto';

const order = [{ paymentDate: 'desc' as const }, { id: 'desc' as const }];
const walletSummary = { select: { id: true, name: true } };

@Injectable()
export class DebtsLoansService {
  constructor(private readonly prisma: PrismaService) {}

  private serialize(row: DebtLoan) {
    const paid = row.totalAmount.minus(row.remainingAmount);
    return {
      ...row,
      totalAmount: Number(row.totalAmount),
      remainingAmount: Number(row.remainingAmount),
      paidAmount: Number(paid),
      paidPercentage: row.totalAmount.gt(0)
        ? Math.max(
            0,
            Math.min(
              100,
              Number(paid.div(row.totalAmount).mul(100).toFixed(2)),
            ),
          )
        : 0,
      interestRate: Number(row.interestRate),
    };
  }

  private payment(row: DebtPayment) {
    return { ...row, amount: Number(row.amount) };
  }

  private amount(value: number, currency: string) {
    if (
      !Number.isFinite(value) ||
      value <= 0 ||
      value > 999999999999 ||
      roundCurrency(value, currency) !== value
    )
      throw new BadRequestException(
        'Số tiền không hợp lệ theo tiền tệ của khoản nợ',
      );
  }

  private async lock(tx: Prisma.TransactionClient, userId: string, id: string) {
    const rows = await tx.$queryRaw<
      DebtLoan[]
    >`SELECT * FROM debts_loans WHERE id = ${id} AND "userId" = ${userId} FOR UPDATE`;
    if (!rows.length)
      throw new NotFoundException('Khoản nợ/cho vay không tồn tại');
    return rows[0];
  }

  async findAll(
    userId: string,
    query?: { type?: DebtType; status?: DebtStatus },
  ) {
    if (
      query?.type !== undefined &&
      !Object.values(DebtType).includes(query.type)
    )
      throw new BadRequestException('Loại khoản nợ không hợp lệ');
    if (
      query?.status !== undefined &&
      !Object.values(DebtStatus).includes(query.status)
    )
      throw new BadRequestException('Trạng thái không hợp lệ');
    const rows = await this.prisma.debtLoan.findMany({
      where: { userId, type: query?.type, status: query?.status },
      include: { _count: { select: { payments: true } } },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
    });
    // Keep currencies separate; summing USD and VND misrepresents the balance.
    const summary = [...new Set(rows.map((row) => row.currency))].map(
      (currency) => {
        const subset = rows.filter((row) => row.currency === currency);
        const sum = (type: DebtType) =>
          subset
            .filter((row) => row.type === type)
            .reduce(
              (total, row) => total.plus(row.remainingAmount),
              new Prisma.Decimal(0),
            );
        const borrowed = sum(DebtType.BORROWED),
          lent = sum(DebtType.LENT);
        return {
          currency,
          remainingBorrowed: Number(borrowed),
          remainingLent: Number(lent),
          netDebtPosition: Number(lent.minus(borrowed)),
        };
      },
    );
    return {
      success: true,
      summary,
      data: rows.map((row) => ({
        ...this.serialize(row),
        paymentCount: row._count.payments,
      })),
    };
  }

  async findOne(userId: string, id: string) {
    const row = await this.prisma.$transaction(
      (tx) =>
        tx.debtLoan.findFirst({
          where: { id, userId },
          include: {
            initialWallet: walletSummary,
            payments: { include: { wallet: walletSummary }, orderBy: order },
          },
        }),
      { isolationLevel: Prisma.TransactionIsolationLevel.RepeatableRead },
    );
    if (!row) throw new NotFoundException('Khoản nợ/cho vay không tồn tại');
    const recorded = row.payments.reduce(
      (sum, payment) => sum.plus(payment.amount),
      new Prisma.Decimal(0),
    );
    return {
      success: true,
      data: {
        ...this.serialize(row),
        openingPaidAmount: Number(
          row.totalAmount.minus(row.remainingAmount).minus(recorded),
        ),
        payments: row.payments.map((payment) => this.payment(payment)),
      },
    };
  }

  async create(userId: string, dto: CreateDebtLoanDto) {
    const fingerprint = createHash('sha256')
      .update(
        JSON.stringify([
          userId,
          dto.personName,
          dto.type,
          dto.totalAmount,
          dto.currency ?? null,
          dto.walletId ?? null,
          dto.interestRate ?? 0,
          dto.dueDate ? new Date(dto.dueDate).toISOString() : null,
        ]),
      )
      .digest('hex');
    try {
      return await this.prisma.$transaction(async (tx) => {
        // Serialize creation retries for this account, including requests without a wallet.
        await tx.$queryRaw`SELECT id FROM users WHERE id = ${userId} FOR UPDATE`;
        const previous = await tx.debtLoan.findUnique({
          where: { requestId: dto.requestId },
        });
        if (previous) {
          const same =
            previous.userId === userId &&
            previous.creationFingerprint === fingerprint;
          if (!same)
            throw new ConflictException(
              'Mã yêu cầu đã được dùng cho khoản nợ khác',
            );
          return {
            success: true,
            data: this.serialize(previous),
            replayed: true,
          };
        }
        const user = await tx.user.findUniqueOrThrow({
          where: { id: userId },
          select: { baseCurrency: true },
        });
        const currency = dto.currency ?? user.baseCurrency;
        this.amount(dto.totalAmount, currency);
        if (dto.walletId)
          await this.moveWallet(
            tx,
            userId,
            dto.walletId,
            currency,
            dto.totalAmount,
            dto.type === DebtType.LENT,
          );
        const row = await tx.debtLoan.create({
          data: {
            userId,
            personName: dto.personName,
            type: dto.type,
            currency,
            totalAmount: dto.totalAmount,
            remainingAmount: dto.totalAmount,
            initialWalletId: dto.walletId,
            requestId: dto.requestId,
            creationFingerprint: fingerprint,
            isTrackingOnly: !dto.walletId,
            dueDate: dto.dueDate ? new Date(dto.dueDate) : null,
            interestRate: dto.interestRate ?? 0,
          },
        });
        return { success: true, data: this.serialize(row) };
      });
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002')
        throw new ConflictException(
          'Mã yêu cầu đã được dùng cho khoản nợ khác',
        );
      throw error;
    }
  }

  private async moveWallet(
    tx: Prisma.TransactionClient,
    userId: string,
    walletId: string,
    currency: string,
    amount: number,
    debit: boolean,
  ) {
    const wallet = await tx.wallet.findFirst({
      where: { id: walletId, userId },
    });
    if (!wallet) throw new NotFoundException('Ví không tồn tại');
    if (wallet.currency !== currency)
      throw new BadRequestException('Ví phải cùng tiền tệ với khoản nợ');
    const change = await tx.wallet.updateMany({
      where: {
        id: walletId,
        userId,
        currency,
        balance: debit
          ? { gte: amount }
          : { lte: new Prisma.Decimal('9999999999999.99').minus(amount) },
      },
      data: { balance: debit ? { decrement: amount } : { increment: amount } },
    });
    if (change.count !== 1)
      throw new BadRequestException(
        'Số dư ví không hợp lệ, không đủ hoặc tiền tệ vừa thay đổi',
      );
    return tx.wallet.findUniqueOrThrow({ where: { id: walletId } });
  }

  async update(userId: string, id: string, dto: UpdateDebtLoanDto) {
    return this.prisma.$transaction(async (tx) => {
      const row = await this.lock(tx, userId, id);
      if (dto.status === DebtStatus.FULLY_PAID && !row.remainingAmount.isZero())
        throw new BadRequestException(
          'Hãy ghi nhận thanh toán để tất toán khoản nợ',
        );
      const updated = await tx.debtLoan.update({
        where: { id },
        data: {
          personName: dto.personName,
          interestRate: dto.interestRate,
          dueDate:
            dto.dueDate === undefined
              ? undefined
              : dto.dueDate === null
                ? null
                : new Date(dto.dueDate),
          status: row.remainingAmount.isZero()
            ? DebtStatus.FULLY_PAID
            : dto.status,
        },
      });
      return { success: true, data: this.serialize(updated) };
    });
  }

  async remove(userId: string, id: string) {
    return this.prisma.$transaction(async (tx) => {
      const row = await this.lock(tx, userId, id);
      const count = await tx.debtPayment.count({ where: { debtLoanId: id } });
      if (
        !row.isTrackingOnly ||
        row.initialWalletId ||
        count > 0 ||
        !row.remainingAmount.equals(row.totalAmount)
      )
        throw new BadRequestException(
          'Khoản nợ đã có luân chuyển tiền hoặc lịch sử thanh toán; hãy giữ lại lịch sử',
        );
      await tx.debtLoan.delete({ where: { id } });
      return { success: true };
    });
  }

  async addPayment(userId: string, id: string, dto: CreateDebtPaymentDto) {
    const fingerprint = createHash('sha256')
      .update(
        JSON.stringify([
          id,
          dto.walletId,
          dto.amount,
          dto.note ?? '',
          dto.paymentDate ? new Date(dto.paymentDate).toISOString() : null,
        ]),
      )
      .digest('hex');
    try {
      return await this.prisma.$transaction(async (tx) => {
        const row = await this.lock(tx, userId, id);
        const previous = await tx.debtPayment.findUnique({
          where: { requestId: dto.requestId },
        });
        if (previous) {
          if (
            previous.debtLoanId !== id ||
            previous.requestFingerprint !== fingerprint
          )
            throw new ConflictException(
              'Mã yêu cầu đã được dùng cho thanh toán khác',
            );
          const wallet = await tx.wallet.findFirstOrThrow({
            where: { id: previous.walletId, userId },
          });
          return {
            success: true,
            data: {
              debtLoan: this.serialize(row),
              payment: this.payment(previous),
              walletNewBalance: Number(wallet.balance),
              replayed: true,
            },
          };
        }
        this.amount(dto.amount, row.currency);
        if (row.remainingAmount.lte(0))
          throw new BadRequestException('Khoản nợ đã được tất toán');
        if (row.remainingAmount.lt(dto.amount))
          throw new BadRequestException('Số tiền vượt quá dư nợ còn lại');
        const wallet = await this.moveWallet(
          tx,
          userId,
          dto.walletId,
          row.currency,
          dto.amount,
          row.type === DebtType.BORROWED,
        );
        const remaining = row.remainingAmount.minus(dto.amount);
        const updated = await tx.debtLoan.update({
          where: { id },
          data: {
            remainingAmount: remaining,
            status: remaining.isZero() ? DebtStatus.FULLY_PAID : row.status,
          },
        });
        const payment = await tx.debtPayment.create({
          data: {
            debtLoanId: id,
            walletId: dto.walletId,
            amount: dto.amount,
            requestId: dto.requestId,
            requestFingerprint: fingerprint,
            note: dto.note || null,
            paymentDate: dto.paymentDate
              ? new Date(dto.paymentDate)
              : undefined,
          },
        });
        return {
          success: true,
          data: {
            debtLoan: this.serialize(updated),
            payment: this.payment(payment),
            walletNewBalance: Number(wallet.balance),
          },
        };
      });
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002')
        throw new ConflictException(
          'Mã yêu cầu đã được dùng cho thanh toán khác',
        );
      throw error;
    }
  }

  async getPayments(userId: string, id: string) {
    const row = await this.prisma.debtLoan.findFirst({
      where: { id, userId },
      select: { id: true },
    });
    if (!row) throw new NotFoundException('Khoản nợ/cho vay không tồn tại');
    const rows = await this.prisma.debtPayment.findMany({
      where: { debtLoanId: id },
      include: { wallet: walletSummary },
      orderBy: order,
    });
    return { success: true, data: rows.map((row) => this.payment(row)) };
  }
}
