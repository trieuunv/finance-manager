import { JwtStrategy } from './jwt.strategy';
jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));
jest.mock('@nestjs/passport', () => ({ PassportStrategy: () => class {} }));

describe('JWT device session enforcement', () => {
  let prisma: any;
  let strategy: JwtStrategy;
  const payload = {
    sub: 'u1',
    sid: 's1',
    purpose: 'access',
    version: 2,
    email: 'fixture@example.com',
  };
  beforeEach(() => {
    prisma = {
      user: {
        findUnique: jest
          .fn()
          .mockResolvedValue({
            id: 'u1',
            sessionVersion: 2,
            twoFactorEnabled: false,
          }),
      },
      authSession: {
        findUnique: jest
          .fn()
          .mockResolvedValue({
            id: 's1',
            userId: 'u1',
            userVersion: 2,
            expiresAt: new Date(Date.now() + 60000),
            revokedAt: null,
            mfaVerifiedAt: null,
          }),
        updateMany: jest.fn(),
      },
    };
    strategy = new JwtStrategy(prisma, {
      getOrThrow: () => 'fixture-secret',
    } as any);
  });
  it('accepts a live session belonging to the JWT subject', async () => {
    await expect(strategy.validate(payload)).resolves.toMatchObject({
      id: 'u1',
      sessionId: 's1',
    });
  });
  it('loads current roles from the database instead of trusting token claims', async () => {
    const injected = { ...payload, role: 'SUPER_ADMIN' };
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 2, role: 'USER', status: 'ACTIVE' });
    await expect(strategy.validate(injected)).resolves.toMatchObject({ role: 'USER' });
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 2, role: 'ADMIN', status: 'ACTIVE' });
    await expect(strategy.validate(payload)).resolves.toMatchObject({ role: 'ADMIN' });
  });
  it('rejects a suspended user even if a session is otherwise valid', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 2, status: 'SUSPENDED' });
    await expect(strategy.validate(payload)).rejects.toThrow();
  });
  it('rejects legacy untracked JWTs after the security migration', async () => {
    await expect(
      strategy.validate({ sub: 'u1', email: 'fixture@example.com' }),
    ).rejects.toThrow();
  });
  it.each([
    null,
    {
      userId: 'other',
      userVersion: 2,
      expiresAt: new Date(Date.now() + 60000),
    },
    { userId: 'u1', userVersion: 2, expiresAt: new Date(0) },
    {
      userId: 'u1',
      userVersion: 2,
      expiresAt: new Date(Date.now() + 60000),
      revokedAt: new Date(),
    },
    { userId: 'u1', userVersion: 1, expiresAt: new Date(Date.now() + 60000) },
  ])(
    'rejects missing, foreign, expired, revoked or stale sessions',
    async (session) => {
      prisma.authSession.findUnique.mockResolvedValue(session);
      await expect(strategy.validate(payload)).rejects.toThrow();
    },
  );
  it('rejects sessions after a password, email or MFA change', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 3 });
    await expect(strategy.validate(payload)).rejects.toThrow();
  });
  it('rejects sessions that did not complete enabled MFA', async () => {
    prisma.user.findUnique.mockResolvedValue({
      id: 'u1',
      sessionVersion: 2,
      twoFactorEnabled: true,
    });
    await expect(strategy.validate(payload)).rejects.toThrow();
  });
});
