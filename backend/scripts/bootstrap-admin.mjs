// An explicit operator command; never run automatically during startup/migration.
import { PrismaClient } from '@prisma/client';
try {
  process.loadEnvFile('.env');
} catch {
  /* Deployment supplies environment. */
}
const args = process.argv.slice(2);
if (args.length !== 2 || args[0] !== '--email' || !args[1].trim()) {
  console.error(
    'Usage: npm run admin:bootstrap -- --email verified@example.com',
  );
  process.exitCode = 1;
} else {
  const prisma = new PrismaClient();
  try {
    const id = await prisma.$transaction(async (tx) => {
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext('finance-manager:admin-rbac'))`;
      if (
        await tx.user.count({
          where: { role: 'SUPER_ADMIN', status: 'ACTIVE', emailVerified: true },
        })
      ) {
        throw new Error(
          'An active verified SUPER_ADMIN already exists; use the protected role-management API.',
        );
      }
      const user = await tx.user.findUnique({
        where: { email: args[1].trim().toLowerCase() },
      });
      if (!user || !user.emailVerified || user.status !== 'ACTIVE') {
        throw new Error(
          'Choose an existing active account whose email has already been verified.',
        );
      }
      await tx.user.update({
        where: { id: user.id },
        data: { role: 'SUPER_ADMIN', sessionVersion: { increment: 1 } },
      });
      await tx.authSession.updateMany({
        where: { userId: user.id, revokedAt: null },
        data: { revokedAt: new Date() },
      });
      await tx.twoFactorChallenge.deleteMany({ where: { userId: user.id } });
      await tx.notificationDevice.updateMany({
        where: { userId: user.id },
        data: { enabled: false, token: null, localEventKeys: [] },
      });
      await tx.adminAuditLog.create({
        data: {
          actorId: user.id,
          actorRole: 'SUPER_ADMIN',
          action: 'SUPER_ADMIN_BOOTSTRAPPED',
          targetType: 'USER',
          targetId: user.id,
          reason: 'Explicit database-operator bootstrap',
          before: { role: user.role },
          after: { role: 'SUPER_ADMIN' },
        },
      });
      return user.id;
    });
    console.log(
      `SUPER_ADMIN bootstrapped for user ${id}. Sign in again to continue.`,
    );
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  } finally {
    await prisma.$disconnect();
  }
}
