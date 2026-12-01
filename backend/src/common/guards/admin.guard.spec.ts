import { ForbiddenException } from '@nestjs/common';
import { AdminGuard } from './admin.guard';

jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));

describe('AdminGuard', () => {
  const guard = new AdminGuard({ get: () => 'admin@example.com' } as any);
  const context = (user: any) =>
    ({ switchToHttp: () => ({ getRequest: () => ({ user }) }) }) as any;
  it('rejects an unverified allowlisted email', () => {
    expect(() =>
      guard.canActivate(
        context({ email: 'admin@example.com', emailVerified: false }),
      ),
    ).toThrow(ForbiddenException);
  });
  it('allows a verified allowlisted email', () => {
    expect(
      guard.canActivate(
        context({ email: 'admin@example.com', emailVerified: true }),
      ),
    ).toBe(true);
  });
  it('rejects verified users outside the allowlist', () => {
    expect(() =>
      guard.canActivate(
        context({ email: 'other@example.com', emailVerified: true }),
      ),
    ).toThrow(ForbiddenException);
  });
});
