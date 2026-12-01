import { UnauthorizedException } from '@nestjs/common';
import { JwtStrategy } from './jwt.strategy';

jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));
jest.mock('@nestjs/passport', () => ({ PassportStrategy: () => class {} }));

describe('JWT session revocation', () => {
  const prisma = { user: { findUnique: jest.fn() } };
  const strategy = new JwtStrategy(
    prisma as any,
    { getOrThrow: () => 'test-secret' } as any,
  );
  it('accepts a current session', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 2 });
    await expect(
      strategy.validate({ sub: 'u1', email: 'a@example.com', version: 2 }),
    ).resolves.toMatchObject({ id: 'u1' });
  });
  it('rejects a session issued before a sensitive change', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 3 });
    await expect(
      strategy.validate({ sub: 'u1', email: 'a@example.com', version: 2 }),
    ).rejects.toThrow(UnauthorizedException);
  });
  it('accepts legacy sessions only until the first sensitive change', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 0 });
    await expect(
      strategy.validate({ sub: 'u1', email: 'a@example.com' }),
    ).resolves.toMatchObject({ id: 'u1' });
    prisma.user.findUnique.mockResolvedValue({ id: 'u1', sessionVersion: 1 });
    await expect(
      strategy.validate({ sub: 'u1', email: 'a@example.com' }),
    ).rejects.toThrow(UnauthorizedException);
  });
});
