import {
  ConflictException,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import * as bcrypt from 'bcrypt';
import { AuthService } from './auth.service';

// @nestjs/jwt ships ESM only, which Jest (CJS) cannot load; the service only needs the token.
jest.mock('@nestjs/jwt', () => ({ JwtService: class {} }));
jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));

const makePrisma = () => ({
  user: { findUnique: jest.fn(), create: jest.fn(), update: jest.fn() },
  passwordReset: {
    create: jest.fn(),
    findFirst: jest.fn(),
    deleteMany: jest.fn(),
  },
});

describe('AuthService', () => {
  let prisma: ReturnType<typeof makePrisma>;
  let sessions: { create: jest.Mock };
  let security: { authenticate: jest.Mock };
  let service: AuthService;

  beforeEach(() => {
    prisma = makePrisma();
    sessions = {
      create: jest
        .fn()
        .mockResolvedValue({
          accessToken: 'jwt-token',
          refreshToken: 'refresh-token',
        }),
    };
    security = {
      authenticate: jest
        .fn()
        .mockResolvedValue({ accessToken: 'jwt-token', user: { id: 'u1' } }),
    };
    service = new AuthService(
      prisma as any,
      sessions as any,
      security as any,
      {} as any,
    );
  });

  describe('register', () => {
    const dto = {
      email: 'A@Test.com',
      password: 'secret123',
      fullName: 'A',
    } as any;

    it('rejects an existing email', async () => {
      prisma.user.findUnique.mockResolvedValue({ id: 'u1' });
      await expect(service.register(dto)).rejects.toThrow(ConflictException);
      expect(prisma.user.create).not.toHaveBeenCalled();
    });

    it('lowercases email, hashes password, creates default cash wallet', async () => {
      prisma.user.findUnique.mockResolvedValue(null);
      prisma.user.create.mockResolvedValue({ id: 'u1', email: 'a@test.com' });

      const res = await service.register(dto);

      const data = prisma.user.create.mock.calls[0][0].data;
      expect(data.email).toBe('a@test.com');
      expect(data.password).not.toBe('secret123');
      expect(await bcrypt.compare('secret123', data.password)).toBe(true);
      expect(data.baseCurrency).toBe('VND');
      expect(data.wallets.create).toMatchObject({ type: 'CASH', balance: 0 });
      expect(sessions.create).toHaveBeenCalledWith(
        'u1',
        expect.objectContaining({ deviceLabel: expect.any(String) }),
      );
      expect(res.accessToken).toBe('jwt-token');
    });

    it('uses the requested base currency', async () => {
      prisma.user.findUnique.mockResolvedValue(null);
      prisma.user.create.mockResolvedValue({ id: 'u1', email: 'a@test.com' });

      await service.register({ ...dto, baseCurrency: 'USD' });

      const data = prisma.user.create.mock.calls[0][0].data;
      expect(data.baseCurrency).toBe('USD');
      expect(data.wallets.create.currency).toBe('USD');
    });
  });

  describe('login', () => {
    it('rejects unknown email', async () => {
      prisma.user.findUnique.mockResolvedValue(null);
      await expect(
        service.login({ email: 'x@y.com', password: 'p' } as any),
      ).rejects.toThrow(UnauthorizedException);
    });

    it('rejects wrong password', async () => {
      prisma.user.findUnique.mockResolvedValue({
        id: 'u1',
        email: 'x@y.com',
        password: await bcrypt.hash('right', 4),
      });
      await expect(
        service.login({ email: 'x@y.com', password: 'wrong' } as any),
      ).rejects.toThrow(UnauthorizedException);
    });

    it('returns token and omits password', async () => {
      prisma.user.findUnique.mockResolvedValue({
        id: 'u1',
        email: 'x@y.com',
        password: await bcrypt.hash('right', 4),
      });
      const res = await service.login({
        email: 'X@Y.com',
        password: 'right',
      } as any);
      expect(prisma.user.findUnique).toHaveBeenCalledWith({
        where: { email: 'x@y.com' },
      });
      expect(res.accessToken).toBe('jwt-token');
      expect(res.user).not.toHaveProperty('password');
    });
  });

  describe('getMe', () => {
    it('throws when user missing', async () => {
      prisma.user.findUnique.mockResolvedValue(null);
      await expect(service.getMe('u1')).rejects.toThrow(NotFoundException);
    });

    it('returns the user', async () => {
      prisma.user.findUnique.mockResolvedValue({ id: 'u1' });
      await expect(service.getMe('u1')).resolves.toEqual({ id: 'u1' });
    });
  });
});
