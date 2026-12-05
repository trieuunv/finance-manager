import { SessionService, tokenHash } from './session.service';

jest.mock('@nestjs/jwt', () => ({ JwtService: class {} }));

describe('device sessions and refresh rotation', () => {
  let prisma: any;
  let jwt: any;
  let service: SessionService;
  const session = {
    id: 's1',
    userId: 'u1',
    userVersion: 4,
    expiresAt: new Date(Date.now() + 60000),
    revokedAt: null,
    mfaVerifiedAt: null,
    user: { sessionVersion: 4, twoFactorEnabled: false },
  };
  beforeEach(() => {
    prisma = {
      user: {
        findUniqueOrThrow: jest
          .fn()
          .mockResolvedValue({ sessionVersion: 4, twoFactorEnabled: false }),
        update: jest.fn(),
      },
      authSession: {
        create: jest.fn().mockResolvedValue(session),
        findMany: jest.fn(),
        update: jest.fn().mockResolvedValue(session),
        updateMany: jest.fn(),
      },
      sessionRefreshToken: {
        findUnique: jest.fn(),
        create: jest.fn(),
        updateMany: jest.fn().mockResolvedValue({ count: 1 }),
      },
      notificationDevice: { updateMany: jest.fn().mockResolvedValue({ count: 0 }) },
    };
    prisma.$transaction = jest.fn((fn) => fn(prisma));
    jwt = { sign: jest.fn().mockReturnValue('access-fixture') };
    service = new SessionService(prisma, jwt);
  });
  it('stores only a refresh digest and issues a short-lived session-bound JWT', async () => {
    const result = await service.create('u1', {
      deviceLabel: 'My phone',
      userAgent: 'Test',
    });
    const data = prisma.authSession.create.mock.calls[0][0].data;
    expect(data.refreshTokens.create.tokenHash).toBe(
      tokenHash(result.refreshToken),
    );
    expect(data.refreshTokens.create).not.toHaveProperty('refreshToken');
    expect(jwt.sign).toHaveBeenCalledWith(
      { sub: 'u1', sid: 's1', version: 4, purpose: 'access' },
      { expiresIn: 900 },
    );
  });
  it('requires two-factor proof before creating a full session', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      sessionVersion: 4,
      twoFactorEnabled: true,
    });
    await expect(service.create('u1')).rejects.toThrow('Two-factor');
    expect(prisma.authSession.create).not.toHaveBeenCalled();
  });
  it('cannot create or refresh sessions for a suspended account', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({ sessionVersion: 4, status: 'SUSPENDED' });
    await expect(service.create('u1')).rejects.toThrow('Tài khoản đã bị tạm khóa');
    expect(prisma.authSession.create).not.toHaveBeenCalled();
    prisma.sessionRefreshToken.findUnique.mockResolvedValue({
      id: 'r1', session: { ...session, user: { ...session.user, status: 'SUSPENDED' } },
    });
    await expect(service.refresh('fixture')).rejects.toThrow();
    expect(prisma.sessionRefreshToken.create).not.toHaveBeenCalled();
  });
  it('rejects primary proof from before a credential change', async () => {
    await expect(
      service.create('u1', undefined, 'password', false, 3),
    ).rejects.toThrow('Credentials changed');
  });
  it('rotates refresh tokens without extending the absolute session lifetime', async () => {
    prisma.sessionRefreshToken.findUnique.mockResolvedValue({
      id: 'r1',
      session,
    });
    const result = await service.refresh('old-refresh-fixture');
    expect(prisma.sessionRefreshToken.create).toHaveBeenCalledWith({
      data: { sessionId: 's1', tokenHash: tokenHash(result.refreshToken) },
    });
    expect(prisma.authSession.update.mock.calls[0][0].data).not.toHaveProperty(
      'expiresAt',
    );
  });
  it('commits family revocation on refresh reuse before returning an error', async () => {
    prisma.sessionRefreshToken.findUnique.mockResolvedValue({
      id: 'r1',
      session,
    });
    prisma.sessionRefreshToken.updateMany.mockResolvedValue({ count: 0 });
    await expect(service.refresh('used-fixture')).rejects.toThrow(
      'expired or revoked',
    );
    expect(prisma.authSession.update).toHaveBeenCalledWith({
      where: { id: 's1' },
      data: { revokedAt: expect.any(Date) },
    });
    expect(await prisma.$transaction.mock.results[0].value).toBeNull();
  });
  it.each([
    { ...session, revokedAt: new Date() },
    { ...session, expiresAt: new Date(0) },
    { ...session, user: { sessionVersion: 5 } },
    { ...session, user: { sessionVersion: 4, twoFactorEnabled: true } },
  ])('rejects inactive refresh sessions', async (inactive) => {
    prisma.sessionRefreshToken.findUnique.mockResolvedValue({
      id: 'r1',
      session: inactive,
    });
    await expect(service.refresh('fixture')).rejects.toThrow();
    expect(prisma.sessionRefreshToken.create).not.toHaveBeenCalled();
  });
  it('restricts single-session revocation to the authenticated owner', async () => {
    await service.revoke('u1', 'foreign-session');
    expect(prisma.authSession.updateMany).toHaveBeenCalledWith({
      where: { id: 'foreign-session', userId: 'u1', revokedAt: null },
      data: { revokedAt: expect.any(Date) },
    });
  });
  it('lists public metadata only and marks the current session', async () => {
    prisma.authSession.findMany.mockResolvedValue([
      { id: 's1', deviceLabel: 'Phone' },
      { id: 's2', deviceLabel: 'Browser' },
    ]);
    const result = await service.list('u1', 's1');
    expect(result.map((s) => s.current)).toEqual([true, false]);
    const query = prisma.authSession.findMany.mock.calls[0][0];
    expect(query.where).toMatchObject({
      userId: 'u1',
      userVersion: 4,
      revokedAt: null,
    });
    expect(query.select).not.toHaveProperty('refreshTokens');
  });
  it('revokes every session and increments the account version atomically', async () => {
    await service.revokeAll('u1');
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 'u1' },
      data: { sessionVersion: { increment: 1 } },
    });
    expect(prisma.authSession.updateMany).toHaveBeenCalledWith({
      where: { userId: 'u1', revokedAt: null },
      data: { revokedAt: expect.any(Date) },
    });
  });
});
