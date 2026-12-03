import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { createHash } from 'crypto';
import { PrismaService } from '../prisma/prisma.service';
import {
  CreateGroupDto,
  CreateGroupExpenseDto,
  CreateSharedWalletDto,
  EditGroupExpenseDto,
  GroupAmountDto,
  InviteMemberDto,
  SettleGroupDto,
  SharedBudgetDto,
} from './dto/group.dto';
import {
  equalShares,
  groupBalances,
  settlementSuggestions,
} from './group-ledger';

type Tx = Prisma.TransactionClient;
const ledgerInclude = {
  members: true,
  expenses: { include: { shares: true } },
  settlements: true,
} as const;

@Injectable()
export class GroupsService {
  constructor(private readonly prisma: PrismaService) {}

  private async access(tx: Tx, userId: string, groupId: string) {
    const member = await tx.groupMember.findFirst({
      where: { groupId, userId, removedAt: null },
      include: { group: true },
    });
    if (!member)
      throw new NotFoundException(
        'Nhóm không tồn tại hoặc bạn không còn quyền truy cập',
      );
    return member;
  }

  private manage(member: Awaited<ReturnType<GroupsService['access']>>) {
    if (member.group.ownerId !== member.userId && member.role !== 'MANAGER')
      throw new ForbiddenException(
        'Chỉ chủ nhóm hoặc quản lý được thực hiện thao tác này',
      );
  }

  private owner(member: Awaited<ReturnType<GroupsService['access']>>) {
    if (member.group.ownerId !== member.userId)
      throw new ForbiddenException('Chỉ chủ nhóm được thực hiện thao tác này');
  }

  // All group writes lock the same row before checking membership and balances.
  // Revocations, competing payments and retries therefore share a single ordering.
  private async write<T>(
    userId: string,
    groupId: string,
    action: (
      tx: Tx,
      member: Awaited<ReturnType<GroupsService['access']>>,
    ) => Promise<T>,
  ) {
    return this.prisma.$transaction(
      async (tx) => {
        await tx.$queryRaw`SELECT id FROM family_groups WHERE id = ${groupId} FOR UPDATE`;
        const member = await this.access(tx, userId, groupId);
        return action(tx, member);
      },
      { timeout: 15000 },
    );
  }

  private async audit(
    tx: Tx,
    member: Awaited<ReturnType<GroupsService['access']>>,
    action: string,
    resourceId: string,
  ) {
    await tx.groupActivity.create({
      data: {
        groupId: member.groupId,
        actorMemberId: member.id,
        actorName: member.name,
        action,
        resourceId,
      },
    });
  }

  private async once<T>(
    tx: Tx,
    userId: string,
    groupId: string,
    kind: string,
    dto: GroupAmountDto,
    operation: () => Promise<T>,
  ) {
    const payloadHash = createHash('sha256')
      .update(
        JSON.stringify(
          Object.fromEntries(
            Object.entries({ userId, kind, ...dto }).sort(([a], [b]) =>
              a.localeCompare(b),
            ),
          ),
        ),
      )
      .digest('hex');
    const where = { groupId_requestId: { groupId, requestId: dto.requestId } };
    const previous = await tx.groupMutation.findUnique({ where });
    if (previous) {
      if (previous.payloadHash !== payloadHash)
        throw new ConflictException('Mã yêu cầu đã dùng cho một thao tác khác');
      return previous.result;
    }
    const result = await operation();
    const json = JSON.parse(JSON.stringify(result)) as Prisma.InputJsonValue;
    await tx.groupMutation.create({
      data: { groupId, requestId: dto.requestId, payloadHash, result: json },
    });
    return result;
  }

  async list(userId: string) {
    return this.prisma.familyGroup.findMany({
      where: { members: { some: { userId, removedAt: null } } },
      select: { id: true, name: true, currency: true, ownerId: true },
      orderBy: { createdAt: 'desc' },
    });
  }

  async create(userId: string, dto: CreateGroupDto) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { fullName: true },
    });
    return this.prisma.familyGroup.create({
      data: {
        ...dto,
        ownerId: userId,
        members: { create: { userId, name: user.fullName } },
      },
    });
  }

  async detail(userId: string, groupId: string) {
    await this.access(this.prisma, userId, groupId);
    const group = await this.prisma.familyGroup.findUniqueOrThrow({
      where: { id: groupId },
      include: {
        ...ledgerInclude,
        wallets: {
          include: {
            contributions: { orderBy: { createdAt: 'desc' }, take: 50 },
          },
        },
        budgets: { orderBy: [{ year: 'desc' }, { month: 'desc' }] },
        activities: { orderBy: { createdAt: 'desc' }, take: 100 },
      },
    });
    // Re-check in the response query so a concurrent revocation cannot expose data.
    if (!group.members.some((m) => m.userId === userId && !m.removedAt))
      throw new NotFoundException('Bạn không còn là thành viên');
    const balances = groupBalances(
      group.members.map((m) => m.id),
      group.expenses,
      group.settlements,
    );
    return {
      ...group,
      members: group.members.map((m) => ({
        ...m,
        balance: balances.get(m.id)!.toNumber(),
        role: group.ownerId === m.userId ? 'OWNER' : m.role,
      })),
      budgets: group.budgets.map((b) => {
        const spent = group.expenses
          .filter(
            (e) =>
              e.expenseDate.getUTCFullYear() === b.year &&
              e.expenseDate.getUTCMonth() + 1 === b.month,
          )
          .reduce((sum, e) => sum.plus(e.amount), new Prisma.Decimal(0));
        const percentage = spent.div(b.limitAmount).times(100).toNumber();
        return {
          ...b,
          spentAmount: spent,
          remaining: b.limitAmount.minus(spent),
          percentage,
          status:
            percentage >= 100
              ? 'EXCEEDED'
              : percentage >= 80
                ? 'WARNING'
                : 'NORMAL',
        };
      }),
      expenses: group.expenses.sort(
        (a, b) => b.expenseDate.getTime() - a.expenseDate.getTime(),
      ),
      suggestions: settlementSuggestions(balances),
    };
  }

  async invitations(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { email: true, emailVerified: true },
    });
    if (!user.emailVerified) return [];
    return this.prisma.groupInvitation.findMany({
      where: { email: user.email.toLowerCase(), expiresAt: { gt: new Date() } },
      include: { group: { select: { name: true, currency: true } } },
    });
  }

  async invite(userId: string, groupId: string, dto: InviteMemberDto) {
    return this.write(userId, groupId, async (tx, member) => {
      this.manage(member);
      const existing = await tx.groupMember.findFirst({
        where: {
          groupId,
          removedAt: null,
          user: { email: { equals: dto.email, mode: 'insensitive' } },
        },
      });
      if (existing)
        throw new BadRequestException('Tài khoản này đã là thành viên');
      const expiresAt = new Date(Date.now() + 7 * 86400000);
      const invitation = await tx.groupInvitation.upsert({
        where: { groupId_email: { groupId, email: dto.email } },
        create: { groupId, email: dto.email, expiresAt },
        update: { expiresAt },
      });
      await this.audit(tx, member, 'INVITE_MEMBER', invitation.id);
      return invitation;
    });
  }

  async pending(userId: string, groupId: string) {
    const member = await this.access(this.prisma, userId, groupId);
    this.manage(member);
    return this.prisma.groupInvitation.findMany({
      where: { groupId },
      orderBy: { createdAt: 'desc' },
    });
  }

  async revokeInvite(userId: string, groupId: string, id: string) {
    return this.write(userId, groupId, async (tx, member) => {
      this.manage(member);
      await tx.groupInvitation.deleteMany({ where: { id, groupId } });
      await this.audit(tx, member, 'REVOKE_INVITATION', id);
      return { success: true };
    });
  }

  async respond(userId: string, invitationId: string, accept: boolean) {
    const invitation = await this.prisma.groupInvitation.findUnique({
      where: { id: invitationId },
    });
    if (!invitation) throw new NotFoundException('Lời mời không tồn tại');
    return this.prisma.$transaction(async (tx) => {
      await tx.$queryRaw`SELECT id FROM family_groups WHERE id = ${invitation.groupId} FOR UPDATE`;
      const user = await tx.user.findUniqueOrThrow({
        where: { id: userId },
        select: { email: true, fullName: true, emailVerified: true },
      });
      if (!user.emailVerified)
        throw new ForbiddenException(
          'Cần xác minh email trong Hồ sơ trước khi nhận lời mời nhóm',
        );
      const current = await tx.groupInvitation.findUnique({
        where: { id: invitationId },
      });
      if (
        !current ||
        current.email !== user.email.toLowerCase() ||
        current.expiresAt <= new Date()
      )
        throw new NotFoundException(
          'Lời mời đã hết hạn, bị thu hồi hoặc không dành cho bạn',
        );
      if (accept) {
        const member = await tx.groupMember.upsert({
          where: { groupId_userId: { groupId: current.groupId, userId } },
          create: { groupId: current.groupId, userId, name: user.fullName },
          update: { name: user.fullName, removedAt: null, role: 'MEMBER' },
        });
        await tx.groupActivity.create({
          data: {
            groupId: current.groupId,
            actorMemberId: member.id,
            actorName: member.name,
            action: 'JOIN_GROUP',
            resourceId: member.id,
          },
        });
      }
      await tx.groupInvitation.delete({ where: { id: invitationId } });
      return { success: true, groupId: current.groupId };
    });
  }

  async role(userId: string, groupId: string, id: string, role: string) {
    return this.write(userId, groupId, async (tx, member) => {
      this.owner(member);
      const target = await tx.groupMember.findFirst({
        where: { id, groupId, removedAt: null },
      });
      if (!target || target.userId === member.group.ownerId)
        throw new BadRequestException('Thành viên không hợp lệ');
      await tx.groupMember.update({ where: { id }, data: { role } });
      await this.audit(tx, member, `ROLE_${role}`, id);
      return { success: true };
    });
  }

  async transfer(userId: string, groupId: string, id: string) {
    return this.write(userId, groupId, async (tx, member) => {
      this.owner(member);
      const target = await tx.groupMember.findFirst({
        where: { id, groupId, removedAt: null, userId: { not: null } },
      });
      if (!target)
        throw new BadRequestException(
          'Chủ nhóm mới phải là thành viên đang hoạt động',
        );
      await tx.familyGroup.update({
        where: { id: groupId },
        data: { ownerId: target.userId! },
      });
      await this.audit(tx, member, 'TRANSFER_OWNERSHIP', id);
      return { success: true };
    });
  }

  async removeMember(userId: string, groupId: string, id?: string) {
    return this.write(userId, groupId, async (tx, member) => {
      if (id && id !== member.id) this.owner(member);
      const target = await tx.groupMember.findFirst({
        where: { id: id ?? member.id, groupId, removedAt: null },
      });
      if (!target) throw new NotFoundException('Thành viên không tồn tại');
      if (target.userId === member.group.ownerId)
        throw new BadRequestException(
          'Cần chuyển quyền sở hữu trước khi rời nhóm',
        );
      const ledger = await tx.familyGroup.findUniqueOrThrow({
        where: { id: groupId },
        include: ledgerInclude,
      });
      const balance = groupBalances(
        ledger.members.map((m) => m.id),
        ledger.expenses,
        ledger.settlements,
      ).get(target.id)!;
      // Owners may revoke immediately; outstanding balances remain visible to the group.
      if (target.id === member.id && !balance.isZero())
        throw new BadRequestException(
          'Cần quyết toán công nợ trước khi rời nhóm',
        );
      await tx.groupMember.update({
        where: { id: target.id },
        data: { removedAt: new Date(), role: 'MEMBER' },
      });
      await this.audit(
        tx,
        member,
        target.id === member.id ? 'LEAVE_GROUP' : 'REMOVE_MEMBER',
        target.id,
      );
      return { success: true };
    });
  }

  async createWallet(
    userId: string,
    groupId: string,
    dto: CreateSharedWalletDto,
  ) {
    return this.write(userId, groupId, async (tx, member) => {
      this.manage(member);
      const wallet = await tx.sharedWallet.create({
        data: { ...dto, groupId },
      });
      await this.audit(tx, member, 'CREATE_WALLET', wallet.id);
      return wallet;
    });
  }

  async contribute(
    userId: string,
    groupId: string,
    walletId: string,
    dto: GroupAmountDto,
  ) {
    return this.write(userId, groupId, (tx, member) =>
      this.once(
        tx,
        userId,
        groupId,
        `contribution:${walletId}`,
        dto,
        async () => {
          const wallet = await tx.sharedWallet.findFirst({
            where: { id: walletId, groupId },
          });
          if (!wallet) throw new NotFoundException('Ví chung không tồn tại');
          if (wallet.balance.plus(dto.amount).gt('9999999999999.99'))
            throw new BadRequestException('Số dư ví chung vượt giới hạn');
          const contribution = await tx.groupContribution.create({
            data: { walletId, memberId: member.id, amount: dto.amount },
          });
          await tx.sharedWallet.update({
            where: { id: walletId },
            data: { balance: { increment: dto.amount } },
          });
          await this.audit(tx, member, 'CONTRIBUTE', contribution.id);
          return contribution;
        },
      ),
    );
  }

  async budget(userId: string, groupId: string, dto: SharedBudgetDto) {
    return this.write(userId, groupId, async (tx, member) => {
      this.manage(member);
      const budget = await tx.sharedBudget.upsert({
        where: {
          groupId_month_year: { groupId, month: dto.month, year: dto.year },
        },
        create: { groupId, ...dto },
        update: { limitAmount: dto.limitAmount },
      });
      await this.audit(tx, member, 'SET_BUDGET', budget.id);
      return budget;
    });
  }

  async expense(userId: string, groupId: string, dto: CreateGroupExpenseDto) {
    return this.write(userId, groupId, (tx, member) =>
      this.once(tx, userId, groupId, 'expense', dto, async () => {
        let shares: ReturnType<typeof equalShares> = [];
        if (dto.walletId) {
          if (dto.memberIds?.length)
            throw new BadRequestException(
              'Chi từ quỹ chung không tạo công nợ cá nhân',
            );
          const wallet = await tx.sharedWallet.findFirst({
            where: { id: dto.walletId, groupId },
          });
          if (!wallet) throw new NotFoundException('Ví chung không tồn tại');
          if (wallet.balance.lt(dto.amount))
            throw new BadRequestException('Số dư ví chung không đủ');
          await tx.sharedWallet.update({
            where: { id: wallet.id },
            data: { balance: { decrement: dto.amount } },
          });
        } else {
          const members = await tx.groupMember.findMany({
            where: { groupId, removedAt: null, userId: { not: null } },
            orderBy: { id: 'asc' },
          });
          const ids = dto.memberIds ?? members.map((m) => m.id);
          if (ids.some((id) => !members.some((m) => m.id === id)))
            throw new BadRequestException(
              'Chỉ được chia cho thành viên đang hoạt động trong nhóm',
            );
          try {
            shares = equalShares(dto.amount, ids);
          } catch {
            throw new BadRequestException(
              'Số tiền quá nhỏ hoặc danh sách chia không hợp lệ',
            );
          }
        }
        const expense = await tx.groupExpense.create({
          data: {
            groupId,
            payerId: member.id,
            walletId: dto.walletId,
            title: dto.title,
            amount: dto.amount,
            expenseDate: new Date(dto.expenseDate),
            shares: { create: shares },
          },
          include: { shares: true },
        });
        await this.audit(tx, member, 'CREATE_EXPENSE', expense.id);
        return expense;
      }),
    );
  }

  async editExpense(
    userId: string,
    groupId: string,
    id: string,
    dto: EditGroupExpenseDto,
  ) {
    return this.write(userId, groupId, async (tx, member) => {
      const expense = await tx.groupExpense.findFirst({
        where: { id, groupId },
      });
      if (!expense) throw new NotFoundException('Chi phí không tồn tại');
      if (expense.payerId !== member.id) this.manage(member);
      const result = await tx.groupExpense.update({
        where: { id },
        data: { title: dto.title },
      });
      await this.audit(tx, member, 'EDIT_EXPENSE_TITLE', id);
      return result;
    });
  }

  async settle(userId: string, groupId: string, dto: SettleGroupDto) {
    return this.write(userId, groupId, (tx, member) =>
      this.once(tx, userId, groupId, 'settlement', dto, async () => {
        if (dto.toMemberId === member.id)
          throw new BadRequestException('Không thể hoàn trả cho chính mình');
        const group = await tx.familyGroup.findUniqueOrThrow({
          where: { id: groupId },
          include: ledgerInclude,
        });
        const recipient = group.members.find((m) => m.id === dto.toMemberId);
        if (!recipient)
          throw new BadRequestException('Người nhận không thuộc nhóm');
        const balances = groupBalances(
          group.members.map((m) => m.id),
          group.expenses,
          group.settlements,
        );
        const debt = balances.get(member.id)!.negated();
        const credit = balances.get(dto.toMemberId)!;
        if (
          debt.lte(0) ||
          credit.lte(0) ||
          debt.lt(dto.amount) ||
          credit.lt(dto.amount)
        )
          throw new BadRequestException('Số tiền vượt quá công nợ hiện tại');
        const payment = await tx.groupSettlement.create({
          data: {
            groupId,
            fromMemberId: member.id,
            toMemberId: dto.toMemberId,
            amount: dto.amount,
          },
        });
        await this.audit(tx, member, 'SETTLE', payment.id);
        return payment;
      }),
    );
  }

  async remove(userId: string, groupId: string) {
    return this.write(userId, groupId, async (tx, member) => {
      this.owner(member);
      const group = await tx.familyGroup.findUniqueOrThrow({
        where: { id: groupId },
        include: { ...ledgerInclude, wallets: true },
      });
      const balances = groupBalances(
        group.members.map((m) => m.id),
        group.expenses,
        group.settlements,
      );
      if (
        [...balances.values()].some((n) => !n.isZero()) ||
        group.wallets.some((w) => !w.balance.isZero())
      )
        throw new BadRequestException(
          'Chỉ xóa nhóm khi đã quyết toán hết công nợ và số dư các quỹ bằng 0',
        );
      // Remove restrictive historical references before cascading memberships.
      await tx.groupExpense.deleteMany({ where: { groupId } });
      await tx.groupContribution.deleteMany({ where: { wallet: { groupId } } });
      await tx.groupSettlement.deleteMany({ where: { groupId } });
      await tx.familyGroup.delete({ where: { id: groupId } });
      return { success: true };
    });
  }
}
