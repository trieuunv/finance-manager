import { ForbiddenException, UnauthorizedException } from '@nestjs/common';
import { Prisma, UserStatus } from '@prisma/client';
import { PrismaService } from '../../prisma/prisma.service';
import { AuthUser } from '../decorators/current-user.decorator';
import { Permission, permissionsFor } from './permissions';

export const ADMIN_LOCK = 'finance-manager:admin-rbac';

export async function adminTransaction<T>(
  prisma: PrismaService,
  actor: AuthUser,
  permission: Permission,
  work: (tx: Prisma.TransactionClient) => Promise<T>,
) {
  return prisma.$transaction(async (tx) => {
    // Serialize administrative writes and bootstrap so role/status decisions cannot race.
    await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${ADMIN_LOCK}))`;
    const user = await tx.user.findUnique({
      where: { id: actor.id },
      select: {
        role: true,
        status: true,
        emailVerified: true,
        sessionVersion: true,
        twoFactorEnabled: true,
      },
    });
    if (
      !user ||
      user.role !== actor.role ||
      user.status !== UserStatus.ACTIVE ||
      !user.emailVerified ||
      !permissionsFor(user.role).includes(permission)
    ) {
      throw new ForbiddenException(
        'Quyền quản trị đã thay đổi. Vui lòng đăng nhập lại.',
      );
    }
    const session = await tx.authSession.findFirst({
      where: {
        id: actor.sessionId,
        userId: actor.id,
        userVersion: user.sessionVersion,
        revokedAt: null,
        expiresAt: { gt: new Date() },
      },
      select: { mfaVerifiedAt: true },
    });
    if (!session || (user.twoFactorEnabled && !session.mfaVerifiedAt)) {
      throw new UnauthorizedException('Phiên quản trị đã hết hạn');
    }
    return work(tx);
  });
}

export async function invalidateUserSessions(
  tx: Prisma.TransactionClient,
  userId: string,
) {
  await tx.user.update({
    where: { id: userId },
    data: { sessionVersion: { increment: 1 } },
  });
  await tx.authSession.updateMany({
    where: { userId, revokedAt: null },
    data: { revokedAt: new Date() },
  });
  await tx.twoFactorChallenge.deleteMany({ where: { userId } });
  await tx.notificationDevice.updateMany({
    where: { userId },
    data: { enabled: false, token: null, localEventKeys: [] },
  });
}

export async function auditAdmin(
  tx: Prisma.TransactionClient,
  actor: AuthUser,
  action: string,
  targetType: string,
  targetId: string,
  reason: string,
  before?: Prisma.InputJsonObject,
  after?: Prisma.InputJsonObject,
) {
  await tx.adminAuditLog.create({
    data: {
      actorId: actor.id,
      actorRole: actor.role,
      action,
      targetType,
      targetId,
      reason,
      before,
      after,
    },
  });
}
