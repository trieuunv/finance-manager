import {
  BadRequestException,
  ConflictException,
  ServiceUnavailableException,
  UnauthorizedException,
} from '@nestjs/common';
import { createHash, generateKeyPairSync } from 'node:crypto';
import * as bcrypt from 'bcrypt';
import * as nodemailer from 'nodemailer';
import { AccountService, profileSelect } from './account.service';

jest.mock('@nestjs/jwt', () => ({ JwtService: class {} }));
jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));
jest.mock('nodemailer', () => ({ createTransport: jest.fn() }));
const hash = (value: string) =>
  createHash('sha256').update(value).digest('hex');

describe('AccountService', () => {
  let service: AccountService;
  let prisma: any;
  let jwt: any;
  let settings: Record<string, string>;
  const sendMail = jest.fn();
  const originalFetch = global.fetch;
  beforeEach(() => {
    jest.clearAllMocks();
    prisma = {
      user: {
        findUnique: jest.fn(),
        findUniqueOrThrow: jest.fn(),
        update: jest.fn(),
        create: jest.fn(),
      },
      emailVerification: {
        findFirst: jest.fn(),
        findUnique: jest.fn(),
        create: jest.fn(),
        delete: jest.fn(),
        deleteMany: jest.fn(),
      },
      appleChallenge: { create: jest.fn(), deleteMany: jest.fn() },
      passwordReset: {
        deleteMany: jest.fn(),
        findFirst: jest.fn(),
        findUnique: jest.fn(),
        create: jest.fn().mockResolvedValue({ id: 'r1' }),
      },
    };
    prisma.$transaction = jest.fn((fn) => fn(prisma));
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      id: 'u1',
      email: 'old@example.com',
      emailVerified: false,
    });
    prisma.emailVerification.create.mockResolvedValue({ id: 'v1' });
    settings = {
      SMTP_HOST: 'localhost',
      MAIL_FROM: 'test@example.com',
      APPLE_CLIENT_ID: 'com.example.app',
    };
    jwt = {
      sign: jest.fn().mockReturnValue('session'),
      verifyAsync: jest.fn(),
    };
    service = new AccountService(
      prisma,
      jwt,
      {
        get: (key: string) => settings[key],
      } as any,
      {
        authenticate: jest.fn().mockResolvedValue({ accessToken: 'session' }),
      } as any,
    );
    (nodemailer.createTransport as jest.Mock).mockReturnValue({ sendMail });
    sendMail.mockResolvedValue({});
  });
  afterEach(() => {
    global.fetch = originalFetch;
  });

  it('updates only the current profile and selects public fields', async () => {
    await service.updateProfile('u1', {
      fullName: 'New name',
      avatarUrl: null,
    });
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 'u1' },
      data: { fullName: 'New name', avatarUrl: null },
      select: profileSelect,
    });
    expect(profileSelect).not.toHaveProperty('password');
    expect(profileSelect).not.toHaveProperty('appleSubject');
  });

  it('requires the correct current password', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      password: await bcrypt.hash('correct', 4),
    });
    await expect(
      service.changePassword('u1', {
        currentPassword: 'wrong',
        newPassword: 'newpass123',
      }),
    ).rejects.toThrow(UnauthorizedException);
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('hashes a replacement password', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      password: await bcrypt.hash('correct', 4),
    });
    await service.changePassword('u1', {
      currentPassword: 'correct',
      newPassword: 'newpass123',
    });
    const encoded = prisma.user.update.mock.calls[0][0].data.password;
    expect(await bcrypt.compare('newpass123', encoded)).toBe(true);
  });

  it('sends the token by email, stores only its hash, and keeps the old email until verification', async () => {
    const result = await service.requestVerification('u1', 'NEW@EXAMPLE.COM');
    const data = prisma.emailVerification.create.mock.calls[0][0].data;
    const token = sendMail.mock.calls[0][0].text.match(/[a-f0-9]{64}/)[0];
    expect(data).toMatchObject({
      userId: 'u1',
      email: 'new@example.com',
      tokenHash: hash(token),
    });
    expect(data.expiresAt.getTime()).toBeGreaterThan(Date.now() + 14 * 60_000);
    expect(JSON.stringify(result)).not.toContain(token);
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('rejects another account email', async () => {
    prisma.user.findUnique.mockResolvedValue({ id: 'other' });
    await expect(
      service.requestVerification('u1', 'taken@example.com'),
    ).rejects.toThrow(ConflictException);
    expect(sendMail).not.toHaveBeenCalled();
  });

  it('limits resend frequency', async () => {
    prisma.emailVerification.findFirst.mockResolvedValue({ id: 'recent' });
    await expect(service.requestVerification('u1')).rejects.toThrow(
      BadRequestException,
    );
  });

  it('removes an undeliverable token and reports SMTP failure', async () => {
    sendMail.mockRejectedValue(new Error('offline'));
    await expect(service.requestVerification('u1')).rejects.toThrow(
      ServiceUnavailableException,
    );
    expect(prisma.emailVerification.delete).toHaveBeenCalledWith({
      where: { id: 'v1' },
    });
  });

  it.each([
    null,
    { id: 'v1', userId: 'other', expiresAt: new Date(Date.now() + 60_000) },
    { id: 'v1', userId: 'u1', expiresAt: new Date(Date.now() - 1) },
  ])(
    'rejects missing, foreign or expired verification tokens: %j',
    async (record) => {
      prisma.emailVerification.findUnique.mockResolvedValue(record);
      await expect(service.verifyEmail('u1', 'a'.repeat(64))).rejects.toThrow(
        BadRequestException,
      );
      expect(prisma.user.update).not.toHaveBeenCalled();
    },
  );

  it('atomically consumes verification, changes email and clears old reset codes', async () => {
    prisma.emailVerification.findUnique.mockResolvedValue({
      id: 'v1',
      userId: 'u1',
      email: 'new@example.com',
      expiresAt: new Date(Date.now() + 60_000),
    });
    prisma.emailVerification.deleteMany.mockResolvedValue({ count: 1 });
    await service.verifyEmail('u1', 'a'.repeat(64));
    expect(prisma.$transaction).toHaveBeenCalled();
    expect(prisma.passwordReset.deleteMany).toHaveBeenCalledWith({
      where: { email: 'old@example.com' },
    });
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 'u1' },
      data: {
        email: 'new@example.com',
        emailVerified: true,
        sessionVersion: { increment: 1 },
      },
      select: profileSelect,
    });
  });

  it('rejects a replay after another request consumed the code', async () => {
    prisma.emailVerification.findUnique.mockResolvedValue({
      id: 'v1',
      userId: 'u1',
      expiresAt: new Date(Date.now() + 60_000),
    });
    prisma.emailVerification.deleteMany.mockResolvedValue({ count: 0 });
    await expect(service.verifyEmail('u1', 'a'.repeat(64))).rejects.toThrow(
      BadRequestException,
    );
  });

  it('creates a random expiring server nonce and stores its digest', async () => {
    const result = await service.appleChallenge();
    expect(result.nonce).toMatch(/^[a-f0-9]{64}$/);
    expect(prisma.appleChallenge.create.mock.calls[0][0].data.nonceHash).toBe(
      hash(result.nonce),
    );
  });

  describe('password recovery', () => {
    it('returns the same response for unknown emails and delivery failures', async () => {
      prisma.user.findUnique.mockResolvedValue(null);
      const unknown = await service.forgotPassword('unknown@example.com');
      prisma.user.findUnique.mockResolvedValue({ email: 'known@example.com' });
      sendMail.mockRejectedValue(new Error('SMTP unavailable'));
      const failed = await service.forgotPassword('known@example.com');
      expect(failed).toEqual(unknown);
      expect(prisma.passwordReset.deleteMany).toHaveBeenCalledWith({
        where: { id: 'r1' },
      });
      expect(failed).not.toHaveProperty('resetToken');
    });

    it('emails a random token and stores its digest instead of the code', async () => {
      prisma.user.findUnique.mockResolvedValue({ email: 'known@example.com' });
      const result = await service.forgotPassword('known@example.com');
      const token = sendMail.mock.calls[0][0].text.match(/[a-f0-9]{64}/)[0];
      expect(prisma.passwordReset.create.mock.calls[0][0].data.token).toBe(
        hash(token),
      );
      expect(JSON.stringify(result)).not.toContain(token);
    });

    it('does not resend within the cooldown', async () => {
      prisma.user.findUnique.mockResolvedValue({ email: 'known@example.com' });
      prisma.passwordReset.findFirst.mockResolvedValue({ id: 'recent' });
      await service.forgotPassword('known@example.com');
      expect(sendMail).not.toHaveBeenCalled();
    });

    it.each([null, { expiresAt: new Date(Date.now() - 1) }])(
      'rejects missing or expired recovery tokens: %j',
      async (record) => {
        prisma.passwordReset.findUnique.mockResolvedValue(record);
        await expect(
          service.resetPassword({
            token: 'a'.repeat(64),
            newPassword: 'newpass123',
          }),
        ).rejects.toThrow(BadRequestException);
        expect(prisma.user.update).not.toHaveBeenCalled();
      },
    );

    it('consumes recovery once and revokes sessions', async () => {
      prisma.passwordReset.findUnique.mockResolvedValue({
        id: 'r1',
        email: 'known@example.com',
        expiresAt: new Date(Date.now() + 60_000),
      });
      prisma.passwordReset.deleteMany.mockResolvedValue({ count: 1 });
      await service.resetPassword({
        token: 'a'.repeat(64),
        newPassword: 'newpass123',
      });
      const data = prisma.user.update.mock.calls[0][0].data;
      expect(data.sessionVersion).toEqual({ increment: 1 });
      expect(await bcrypt.compare('newpass123', data.password)).toBe(true);
      prisma.passwordReset.deleteMany.mockResolvedValue({ count: 0 });
      await expect(
        service.resetPassword({
          token: 'a'.repeat(64),
          newPassword: 'newpass123',
        }),
      ).rejects.toThrow(BadRequestException);
    });
  });

  it('prevents removing the last sign-in method', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      password: null,
      appleSubject: 'apple-1',
    });
    await expect(service.unlinkApple('u1', 'irrelevant')).rejects.toThrow(
      BadRequestException,
    );
    expect(prisma.user.update).not.toHaveBeenCalled();
  });

  it('requires identity confirmation to unlink Apple', async () => {
    prisma.user.findUniqueOrThrow.mockResolvedValue({
      password: await bcrypt.hash('correct', 4),
      appleSubject: 'apple-1',
    });
    await expect(service.unlinkApple('u1', 'wrong')).rejects.toThrow(
      UnauthorizedException,
    );
    await service.unlinkApple('u1', 'correct');
    expect(prisma.user.update).toHaveBeenCalledWith({
      where: { id: 'u1' },
      data: { appleSubject: null, sessionVersion: { increment: 1 } },
    });
  });

  describe('Apple identity verification', () => {
    const nonce = 'a'.repeat(64);
    let dto: any;
    let signingKey: string;
    beforeEach(() => {
      const { publicKey, privateKey } = generateKeyPairSync('rsa', {
        modulusLength: 2048,
      });
      signingKey = privateKey
        .export({ type: 'pkcs8', format: 'pem' })
        .toString();
      global.fetch = jest.fn().mockResolvedValue({
        ok: true,
        json: async () => ({
          keys: [
            {
              ...publicKey.export({ format: 'jwk' }),
              kid: 'test',
              alg: 'RS256',
            },
          ],
        }),
      });
      dto = {
        nonce,
        identityToken: `${Buffer.from(JSON.stringify({ alg: 'RS256', kid: 'test' })).toString('base64url')}.payload.signature`,
      };
      jwt.verifyAsync.mockResolvedValue({
        sub: 'apple-1',
        nonce,
        email: 'apple@example.com',
        email_verified: 'true',
      });
      prisma.appleChallenge.deleteMany.mockResolvedValue({ count: 1 });
    });

    it('checks signature algorithm, issuer, audience and uses subject for returning users', async () => {
      prisma.user.findUnique.mockResolvedValue({
        id: 'u1',
        email: 'changed@example.com',
      });
      const result = await service.appleLogin(dto);
      expect(jwt.verifyAsync).toHaveBeenCalledWith(
        dto.identityToken,
        expect.objectContaining({
          algorithms: ['RS256'],
          issuer: 'https://appleid.apple.com',
          audience: 'com.example.app',
        }),
      );
      expect(prisma.user.findUnique).toHaveBeenCalledWith({
        where: { appleSubject: 'apple-1' },
        select: profileSelect,
      });
      expect(result.accessToken).toBe('session');
    });

    it.each([
      {
        issuer: 'https://attacker.example',
        audience: 'com.example.app',
        expiresIn: 60,
      },
      {
        issuer: 'https://appleid.apple.com',
        audience: 'another.app',
        expiresIn: 60,
      },
      {
        issuer: 'https://appleid.apple.com',
        audience: 'com.example.app',
        expiresIn: -1,
      },
    ])('rejects a signed token with invalid claims: %j', async (options) => {
      const tokens = require('jsonwebtoken');
      jwt.verifyAsync.mockImplementation(async (token, opts) =>
        tokens.verify(token, opts.secret, {
          algorithms: opts.algorithms,
          issuer: opts.issuer,
          audience: opts.audience,
        }),
      );
      dto.identityToken = tokens.sign({ sub: 'apple-1', nonce }, signingKey, {
        algorithm: 'RS256',
        keyid: 'test',
        ...options,
      });
      await expect(service.appleLogin(dto)).rejects.toThrow(
        UnauthorizedException,
      );
      expect(prisma.user.findUnique).not.toHaveBeenCalled();
    });

    it('accepts an authentic signed token through the configured trust key', async () => {
      const tokens = require('jsonwebtoken');
      jwt.verifyAsync.mockImplementation(async (token, opts) =>
        tokens.verify(token, opts.secret, {
          algorithms: opts.algorithms,
          issuer: opts.issuer,
          audience: opts.audience,
        }),
      );
      dto.identityToken = tokens.sign({ sub: 'apple-1', nonce }, signingKey, {
        algorithm: 'RS256',
        keyid: 'test',
        issuer: 'https://appleid.apple.com',
        audience: 'com.example.app',
        expiresIn: 60,
      });
      prisma.user.findUnique.mockResolvedValue({
        id: 'u1',
        email: 'known@example.com',
      });
      await expect(service.appleLogin(dto)).resolves.toMatchObject({
        accessToken: 'session',
      });
    });

    it('rejects a token signed by a foreign key', async () => {
      const tokens = require('jsonwebtoken');
      const { privateKey } = generateKeyPairSync('rsa', {
        modulusLength: 2048,
      });
      jwt.verifyAsync.mockImplementation(async (token, opts) =>
        tokens.verify(token, opts.secret, {
          algorithms: opts.algorithms,
          issuer: opts.issuer,
          audience: opts.audience,
        }),
      );
      dto.identityToken = tokens.sign({ sub: 'apple-1', nonce }, privateKey, {
        algorithm: 'RS256',
        keyid: 'test',
        issuer: 'https://appleid.apple.com',
        audience: 'com.example.app',
        expiresIn: 60,
      });
      await expect(service.appleLogin(dto)).rejects.toThrow(
        UnauthorizedException,
      );
    });

    it('rejects invalid signatures before consuming the nonce', async () => {
      jwt.verifyAsync.mockRejectedValue(new Error('bad signature'));
      await expect(service.appleLogin(dto)).rejects.toThrow(
        UnauthorizedException,
      );
      expect(prisma.appleChallenge.deleteMany).not.toHaveBeenCalled();
    });

    it('rejects a mismatched nonce', async () => {
      jwt.verifyAsync.mockResolvedValue({ sub: 'apple-1', nonce: 'wrong' });
      await expect(service.appleLogin(dto)).rejects.toThrow(
        UnauthorizedException,
      );
    });

    it('rejects replayed or expired nonces', async () => {
      prisma.appleChallenge.deleteMany.mockResolvedValue({ count: 0 });
      await expect(service.appleLogin(dto)).rejects.toThrow(
        UnauthorizedException,
      );
      expect(prisma.user.findUnique).not.toHaveBeenCalled();
    });

    it('creates a verified Apple account and default wallet without a password', async () => {
      prisma.user.create.mockResolvedValue({
        id: 'new',
        email: 'apple@example.com',
      });
      await service.appleLogin(dto);
      const data = prisma.user.create.mock.calls[0][0].data;
      expect(data).toMatchObject({
        appleSubject: 'apple-1',
        emailVerified: true,
        wallets: { create: { type: 'CASH' } },
      });
      expect(data).not.toHaveProperty('password');
    });

    it('does not silently merge an existing email account', async () => {
      prisma.user.create.mockRejectedValue({ code: 'P2002' });
      await expect(service.appleLogin(dto)).rejects.toThrow(ConflictException);
    });

    it('requires the existing password before linking a provider', async () => {
      prisma.user.findUniqueOrThrow.mockResolvedValue({
        password: await bcrypt.hash('correct', 4),
      });
      await expect(
        service.linkApple('u1', { ...dto, currentPassword: 'wrong' }),
      ).rejects.toThrow(UnauthorizedException);
      expect(jwt.verifyAsync).not.toHaveBeenCalled();
    });

    it('links a verified subject to the authenticated account and revokes sessions', async () => {
      prisma.user.findUniqueOrThrow.mockResolvedValue({
        password: await bcrypt.hash('correct', 4),
      });
      await service.linkApple('u1', { ...dto, currentPassword: 'correct' });
      expect(prisma.user.update).toHaveBeenCalledWith({
        where: { id: 'u1' },
        data: { appleSubject: 'apple-1', sessionVersion: { increment: 1 } },
      });
    });

    it('rejects linking a subject already owned by another account', async () => {
      prisma.user.findUniqueOrThrow.mockResolvedValue({
        password: await bcrypt.hash('correct', 4),
      });
      prisma.user.update.mockRejectedValue({ code: 'P2002' });
      await expect(
        service.linkApple('u1', { ...dto, currentPassword: 'correct' }),
      ).rejects.toThrow(ConflictException);
    });
  });
});
