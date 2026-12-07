import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma, UserRole, UserStatus } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { AuthUser } from '../common/decorators/current-user.decorator';
import {
  adminTransaction,
  auditAdmin,
  invalidateUserSessions,
} from '../common/security/admin-transaction';
import { Permission, permissionsFor } from '../common/security/permissions';
import {
  AdminReasonDto,
  AuditQueryDto,
  ChangeRoleDto,
  ChangeStatusDto,
  CreateSystemCategoryDto,
  PageDto,
  UpdateSystemCategoryDto,
  UsersQueryDto,
  SystemCategoriesQueryDto,
  UpdateAdminUserDto,
  AdminRatesQueryDto,
} from './dto/admin.dto';

export const adminUserSelect = {
  id: true,
  email: true,
  fullName: true,
  role: true,
  status: true,
  emailVerified: true,
  twoFactorEnabled: true,
  createdAt: true,
  updatedAt: true,
} as const;

@Injectable()
export class AdminService {
  constructor(private readonly prisma: PrismaService) {}

  me(user: AuthUser) {
    return {
      success: true,
      data: {
        id: user.id,
        role: user.role,
        permissions: permissionsFor(user.role),
      },
    };
  }

  async overview() {
    const [
      users,
      activeUsers,
      suspendedUsers,
      admins,
      wallets,
      transactions,
      systemCategories,
    ] = await this.prisma.$transaction(
      [
        this.prisma.user.count(),
        this.prisma.user.count({ where: { status: 'ACTIVE' } }),
        this.prisma.user.count({ where: { status: 'SUSPENDED' } }),
        this.prisma.user.count({
          where: { role: { in: ['ADMIN', 'SUPER_ADMIN'] }, status: 'ACTIVE' },
        }),
        this.prisma.wallet.count(),
        this.prisma.transaction.count(),
        this.prisma.category.count({ where: { userId: null } }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return {
      success: true,
      data: {
        users,
        activeUsers,
        suspendedUsers,
        admins,
        wallets,
        transactions,
        systemCategories,
      },
    };
  }

  async users(query: UsersQueryDto) {
    const where: Prisma.UserWhereInput = {
      role: query.role,
      status: query.status,
      ...(query.verified !== undefined
        ? { emailVerified: query.verified === 'true' }
        : {}),
      ...(query.search
        ? {
            OR: [
              { id: query.search },
              { email: { contains: query.search, mode: 'insensitive' } },
              { fullName: { contains: query.search, mode: 'insensitive' } },
            ],
          }
        : {}),
    };
    const orderBy: Prisma.UserOrderByWithRelationInput[] =
      query.sort === 'name_asc' || query.sort === 'name_desc'
        ? [
            { fullName: query.sort === 'name_asc' ? 'asc' : 'desc' },
            { id: 'asc' },
          ]
        : [
            { createdAt: query.sort === 'oldest' ? 'asc' : 'desc' },
            { id: query.sort === 'oldest' ? 'asc' : 'desc' },
          ];
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.user.findMany({
          where,
          select: adminUserSelect,
          orderBy,
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.user.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(data, total, query);
  }

  async operations(days: number, now = new Date()) {
    // Prisma DateTime columns are UTC timestamps without a zone. Bind explicit
    // UTC text casts here so raw-query comparisons do not inherit the DB time zone.
    const since = new Date(
      Date.UTC(
        now.getUTCFullYear(),
        now.getUTCMonth(),
        now.getUTCDate() - days + 1,
      ),
    );
    return this.prisma.$transaction(
      async (tx) => {
        const [
          sessionRows,
          unverifiedUsers,
          mfaEnabledUsers,
          recurringDue,
          signups,
          actions,
          deliveryRows,
        ] = await Promise.all([
          tx.$queryRaw<
            { count: number }[]
          >`SELECT COUNT(*)::int AS count FROM auth_sessions s JOIN users u ON u.id = s."userId"
          WHERE s."revokedAt" IS NULL AND s."expiresAt" > ${now.toISOString()}::timestamp AND s."userVersion" = u."sessionVersion"
          AND u.status = 'ACTIVE' AND (NOT u."twoFactorEnabled" OR s."mfaVerifiedAt" IS NOT NULL)`,
          tx.user.count({ where: { status: 'ACTIVE', emailVerified: false } }),
          tx.user.count({
            where: { status: 'ACTIVE', twoFactorEnabled: true },
          }),
          tx.recurringTransaction.count({
            where: { isActive: true, nextExecutionDate: { lte: now } },
          }),
          tx.$queryRaw<
            { day: string; count: number }[]
          >`SELECT to_char("createdAt", 'YYYY-MM-DD') AS day, COUNT(*)::int AS count
          FROM users WHERE "createdAt" >= ${since.toISOString()}::timestamp AND "createdAt" <= ${now.toISOString()}::timestamp GROUP BY 1 ORDER BY 1`,
          tx.$queryRaw<
            { day: string; count: number }[]
          >`SELECT to_char("createdAt", 'YYYY-MM-DD') AS day, COUNT(*)::int AS count
          FROM admin_audit_logs WHERE "createdAt" >= ${since.toISOString()}::timestamp AND "createdAt" <= ${now.toISOString()}::timestamp GROUP BY 1 ORDER BY 1`,
          tx.notificationDelivery.groupBy({
            by: ['status'],
            where: {
              event: {
                cancelledAt: null,
                scheduledFor: { gte: since, lte: now },
              },
            },
            _count: { _all: true },
          }),
        ]);
        const signupDays = new Map(signups.map((row) => [row.day, row.count]));
        const actionDays = new Map(actions.map((row) => [row.day, row.count]));
        const series = Array.from({ length: days }, (_, index) => {
          const day = new Date(since.getTime() + index * 86400000)
            .toISOString()
            .slice(0, 10);
          return {
            day,
            newUsers: signupDays.get(day) ?? 0,
            adminActions: actionDays.get(day) ?? 0,
          };
        });
        const deliveries = {
          pending: 0,
          sending: 0,
          sent: 0,
          local: 0,
          skipped: 0,
          attention: 0,
          other: 0,
        };
        const stateKeys: Record<string, keyof typeof deliveries> = {
          PENDING: 'pending',
          SENDING: 'sending',
          SENT: 'sent',
          LOCAL: 'local',
          SKIPPED: 'skipped',
        };
        for (const row of deliveryRows) {
          const key = ['UNKNOWN', 'RETRY', 'EXPIRED', 'UNCONFIGURED'].includes(
            row.status,
          )
            ? 'attention'
            : (stateKeys[row.status] ?? 'other');
          deliveries[key] += row._count._all;
        }
        return {
          success: true,
          data: {
            generatedAt: now.toISOString(),
            days,
            timeZone: 'UTC',
            summary: {
              validSessions: sessionRows[0].count,
              unverifiedUsers,
              mfaEnabledUsers,
              recurringDue,
              newUsers: series.reduce((sum, row) => sum + row.newUsers, 0),
              adminActions: series.reduce(
                (sum, row) => sum + row.adminActions,
                0,
              ),
            },
            deliveries,
            series,
          },
        };
      },
      { isolationLevel: 'RepeatableRead' },
    );
  }

  async user(id: string) {
    const data = await this.prisma.user.findUnique({
      where: { id },
      select: adminUserSelect,
    });
    if (!data) throw new NotFoundException('Tài khoản không tồn tại');
    return { success: true, data };
  }

  private async target(
    tx: Prisma.TransactionClient,
    actor: AuthUser,
    id: string,
  ) {
    if (actor.id === id)
      throw new ForbiddenException(
        'Dùng phần hồ sơ và bảo mật để quản lý tài khoản của chính bạn',
      );
    const user = await tx.user.findUnique({
      where: { id },
      select: adminUserSelect,
    });
    if (!user) throw new NotFoundException('Tài khoản không tồn tại');
    if (actor.role === UserRole.ADMIN && user.role !== UserRole.USER) {
      throw new ForbiddenException('ADMIN chỉ được quản lý tài khoản USER');
    }
    return user;
  }

  private async preserveSuperAdmin(
    tx: Prisma.TransactionClient,
    user: { role: UserRole; status: UserStatus; emailVerified: boolean },
  ) {
    if (
      user.role === UserRole.SUPER_ADMIN &&
      user.status === UserStatus.ACTIVE &&
      user.emailVerified &&
      (await tx.user.count({
        where: {
          role: UserRole.SUPER_ADMIN,
          status: UserStatus.ACTIVE,
          emailVerified: true,
        },
      })) <= 1
    ) {
      throw new ConflictException(
        'Phải giữ ít nhất một SUPER_ADMIN đang hoạt động và đã xác minh email',
      );
    }
  }

  changeRole(actor: AuthUser, id: string, dto: ChangeRoleDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.RolesManage,
      async (tx) => {
        const before = await this.target(tx, actor, id);
        if (
          dto.role !== UserRole.USER &&
          (!before.emailVerified || before.status !== UserStatus.ACTIVE)
        ) {
          throw new BadRequestException(
            'Tài khoản quản trị phải đang hoạt động và đã xác minh email',
          );
        }
        if (before.role !== dto.role) {
          await this.preserveSuperAdmin(tx, before);
          await tx.user.update({ where: { id }, data: { role: dto.role } });
          await invalidateUserSessions(tx, id);
          await auditAdmin(
            tx,
            actor,
            'USER_ROLE_CHANGED',
            'USER',
            id,
            dto.reason,
            { role: before.role },
            { role: dto.role },
          );
        }
        return {
          success: true,
          data: await tx.user.findUniqueOrThrow({
            where: { id },
            select: adminUserSelect,
          }),
        };
      },
    );
  }

  changeStatus(actor: AuthUser, id: string, dto: ChangeStatusDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.UsersManage,
      async (tx) => {
        const before = await this.target(tx, actor, id);
        this.checkAccountVersion(before, dto.expectedUpdatedAt);
        if (
          dto.expectedStatus !== undefined &&
          before.status !== dto.expectedStatus
        ) {
          throw new ConflictException(
            'Tài khoản đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
          );
        }
        if (before.status !== dto.status) {
          if (dto.status === UserStatus.SUSPENDED)
            await this.preserveSuperAdmin(tx, before);
          const updated = await tx.user.updateMany({
            where: { id, updatedAt: before.updatedAt },
            data: { status: dto.status },
          });
          if (updated.count !== 1) {
            throw new ConflictException(
              'Tài khoản đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
            );
          }
          await invalidateUserSessions(tx, id);
          await auditAdmin(
            tx,
            actor,
            'USER_STATUS_CHANGED',
            'USER',
            id,
            dto.reason,
            { status: before.status },
            { status: dto.status },
          );
        }
        return {
          success: true,
          data: await tx.user.findUniqueOrThrow({
            where: { id },
            select: adminUserSelect,
          }),
        };
      },
    );
  }

  revokeSessions(actor: AuthUser, id: string, dto: AdminReasonDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.UsersManage,
      async (tx) => {
        await this.target(tx, actor, id);
        await invalidateUserSessions(tx, id);
        await auditAdmin(
          tx,
          actor,
          'USER_SESSIONS_REVOKED',
          'USER',
          id,
          dto.reason,
        );
        return { success: true };
      },
    );
  }

  private checkAccountVersion(user: { updatedAt: Date }, expected?: string) {
    if (
      expected !== undefined &&
      user.updatedAt.getTime() !== new Date(expected).getTime()
    ) {
      throw new ConflictException(
        'Tài khoản đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
      );
    }
  }

  updateUser(actor: AuthUser, id: string, dto: UpdateAdminUserDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.UsersManage,
      async (tx) => {
        const before = await this.target(tx, actor, id);
        this.checkAccountVersion(before, dto.expectedUpdatedAt);
        if (before.fullName !== dto.fullName) {
          // A conditional write also detects concurrent self-service profile edits.
          const updated = await tx.user.updateMany({
            where: { id, updatedAt: before.updatedAt },
            data: { fullName: dto.fullName },
          });
          if (updated.count !== 1) {
            throw new ConflictException(
              'Tài khoản đã thay đổi. Tải lại dữ liệu trước khi tiếp tục.',
            );
          }
          // Retain the changed field, not personal profile snapshots, in durable audit history.
          await auditAdmin(
            tx,
            actor,
            'USER_PROFILE_UPDATED',
            'USER',
            id,
            dto.reason,
            undefined,
            { fields: ['fullName'] },
          );
        }
        return {
          success: true,
          data: await tx.user.findUniqueOrThrow({
            where: { id },
            select: adminUserSelect,
          }),
        };
      },
    );
  }

  async audit(query: AuditQueryDto) {
    if (query.startDate && query.endDate && query.startDate > query.endDate) {
      throw new BadRequestException(
        'Ngày bắt đầu phải trước hoặc bằng ngày kết thúc',
      );
    }
    // Calendar-day filters use UTC; an exclusive next-day bound includes every
    // event on the end date, even when timestamps have sub-second precision.
    const until = query.endDate
      ? new Date(`${query.endDate}T00:00:00Z`)
      : undefined;
    if (until) until.setUTCDate(until.getUTCDate() + 1);
    const where: Prisma.AdminAuditLogWhereInput = {
      actorId: query.actorId,
      actorRole: query.actorRole,
      action: query.action,
      targetType: query.targetType,
      targetId: query.targetId,
      createdAt: {
        gte: query.startDate
          ? new Date(`${query.startDate}T00:00:00Z`)
          : undefined,
        lt: until,
      },
    };
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.adminAuditLog.findMany({
          where,
          orderBy: [
            { createdAt: query.sort === 'oldest' ? 'asc' : 'desc' },
            { id: query.sort === 'oldest' ? 'asc' : 'desc' },
          ],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.adminAuditLog.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(data, total, query);
  }

  async exchangeRates(query: AdminRatesQueryDto) {
    if (query.startDate && query.endDate && query.startDate > query.endDate) {
      throw new BadRequestException(
        'Ngày bắt đầu phải trước hoặc bằng ngày kết thúc',
      );
    }
    const where: Prisma.ExchangeRateWhereInput = {
      fromCurrency: query.from,
      toCurrency: query.to,
      effectiveDate: {
        gte: query.startDate ? new Date(query.startDate) : undefined,
        lte: query.endDate ? new Date(query.endDate) : undefined,
      },
    };
    const [rows, total] = await this.prisma.$transaction(
      [
        this.prisma.exchangeRate.findMany({
          where,
          orderBy: [{ effectiveDate: 'desc' }, { id: 'asc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.exchangeRate.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(
      rows.map((row) => ({ ...row, rate: Number(row.rate) })),
      total,
      query,
    );
  }

  async categories(query: SystemCategoriesQueryDto) {
    const where: Prisma.CategoryWhereInput = {
      userId: null,
      ...(query.search
        ? { name: { contains: query.search, mode: 'insensitive' } }
        : {}),
      type: query.type,
      isArchived:
        query.archived == null ? undefined : query.archived === 'true',
      ...(query.rootOnly === 'true' ? { parentId: null } : {}),
    };
    const [data, total] = await this.prisma.$transaction(
      [
        this.prisma.category.findMany({
          where,
          include: { parent: { select: { id: true, name: true } } },
          orderBy: [{ name: 'asc' }, { id: 'asc' }],
          skip: (query.page - 1) * query.limit,
          take: query.limit,
        }),
        this.prisma.category.count({ where }),
      ],
      { isolationLevel: 'RepeatableRead' },
    );
    return this.page(data, total, query);
  }

  createCategory(actor: AuthUser, dto: CreateSystemCategoryDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.CategoriesManage,
      async (tx) => {
        if (dto.parentId) {
          const parent = await tx.category.findFirst({
            where: { id: dto.parentId, userId: null, isArchived: false },
          });
          if (!parent || parent.parentId || parent.type !== dto.type) {
            throw new BadRequestException(
              'Danh mục cha phải là danh mục hệ thống gốc cùng loại và chưa lưu trữ',
            );
          }
        }
        const data = await tx.category.create({
          data: {
            userId: null,
            name: dto.name,
            type: dto.type,
            parentId: dto.parentId,
            icon: dto.icon,
            color: dto.color,
          },
        });
        await auditAdmin(
          tx,
          actor,
          'SYSTEM_CATEGORY_CREATED',
          'CATEGORY',
          data.id,
          dto.reason,
          undefined,
          {
            name: data.name,
            type: data.type,
            parentId: data.parentId,
            icon: data.icon,
            color: data.color,
            isArchived: data.isArchived,
          },
        );
        return { success: true, data };
      },
    );
  }

  updateCategory(actor: AuthUser, id: string, dto: UpdateSystemCategoryDto) {
    return adminTransaction(
      this.prisma,
      actor,
      Permission.CategoriesManage,
      async (tx) => {
        const before = await tx.category.findFirst({
          where: { id, userId: null },
        });
        if (!before)
          throw new NotFoundException('Danh mục hệ thống không tồn tại');
        const { reason, expectedUpdatedAt, ...changes } = dto;
        if (
          expectedUpdatedAt &&
          before.updatedAt.getTime() !== new Date(expectedUpdatedAt).getTime()
        ) {
          throw new ConflictException(
            'Danh mục đã thay đổi. Vui lòng tải lại dữ liệu.',
          );
        }
        if (!Object.values(changes).some((value) => value !== undefined))
          throw new BadRequestException('Cần ít nhất một thay đổi danh mục');
        if (dto.isArchived === false && before.parentId) {
          const parent = await tx.category.findUniqueOrThrow({
            where: { id: before.parentId },
          });
          if (parent.isArchived)
            throw new BadRequestException('Cần khôi phục danh mục cha trước');
        }
        const data = await tx.category.update({ where: { id }, data: changes });
        const children =
          dto.isArchived === true
            ? await tx.category.findMany({
                where: { parentId: id, userId: null, isArchived: false },
                select: { id: true },
              })
            : [];
        const archivedChildren = children.length;
        if (children.length) {
          await tx.category.updateMany({
            where: { id: { in: children.map((child) => child.id) } },
            data: { isArchived: true },
          });
          // A child history must explain changes caused by archiving its parent.
          for (const child of children) {
            await auditAdmin(
              tx,
              actor,
              'SYSTEM_CATEGORY_UPDATED',
              'CATEGORY',
              child.id,
              reason,
              { isArchived: false },
              { isArchived: true, sourceCategoryId: id },
            );
          }
        }
        await auditAdmin(
          tx,
          actor,
          'SYSTEM_CATEGORY_UPDATED',
          'CATEGORY',
          id,
          reason,
          {
            name: before.name,
            icon: before.icon,
            color: before.color,
            isArchived: before.isArchived,
          },
          {
            name: data.name,
            icon: data.icon,
            color: data.color,
            isArchived: data.isArchived,
            archivedChildren,
          },
        );
        return { success: true, data };
      },
    );
  }

  private page<T>(data: T[], total: number, query: PageDto) {
    return {
      success: true,
      data,
      meta: {
        total,
        page: query.page,
        limit: query.limit,
        totalPages: Math.ceil(total / query.limit),
      },
    };
  }
}
