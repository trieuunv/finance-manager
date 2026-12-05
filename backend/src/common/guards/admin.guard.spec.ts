import { ExecutionContext, ForbiddenException } from '@nestjs/common';
import { UserRole, UserStatus } from '@prisma/client';
import { AdminGuard } from './admin.guard';

export const requestContext = (user: unknown) =>
  ({
    switchToHttp: () => ({ getRequest: () => ({ user }) }),
  }) as unknown as ExecutionContext;

describe('database-backed AdminGuard', () => {
  const guard = new AdminGuard();
  it.each([UserRole.ADMIN, UserRole.SUPER_ADMIN])(
    'allows active verified %s',
    (role) => {
      expect(
        guard.canActivate(
          requestContext({
            role,
            status: UserStatus.ACTIVE,
            emailVerified: true,
          }),
        ),
      ).toBe(true);
    },
  );
  it.each([
    undefined,
    {},
    { email: 'admin@example.com', emailVerified: true },
    { role: UserRole.USER, status: UserStatus.ACTIVE, emailVerified: true },
    { role: UserRole.ADMIN, status: UserStatus.ACTIVE, emailVerified: false },
    { role: UserRole.ADMIN, status: UserStatus.SUSPENDED, emailVerified: true },
    { role: 'OWNER', status: UserStatus.ACTIVE, emailVerified: true },
  ])(
    'denies missing/invalid roles, unverified and suspended accounts: %j',
    (user) => {
      expect(() => guard.canActivate(requestContext(user))).toThrow(
        ForbiddenException,
      );
    },
  );
});
