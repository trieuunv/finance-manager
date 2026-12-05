import {
  BadRequestException,
  Injectable,
  ServiceUnavailableException,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Prisma, User, UserStatus } from '@prisma/client';
import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import * as bcrypt from 'bcrypt';
import { PrismaService } from '../prisma/prisma.service';
import {
  defaultDevice,
  DeviceInfo,
  SessionService,
  tokenHash,
} from './session.service';
import { generateTotpSecret, matchingTotpStep } from './totp';
import { IdentityDto, TwoFactorChallengeDto } from './dto/security.dto';

@Injectable()
export class SecurityService {
  constructor(
    private prisma: PrismaService,
    private config: ConfigService,
    private sessions: SessionService,
  ) {}

  private key() {
    const value = this.config.get<string>('MFA_ENCRYPTION_KEY');
    const key = value ? Buffer.from(value, 'base64') : Buffer.alloc(0);
    if (key.length !== 32)
      throw new ServiceUnavailableException(
        'Two-factor encryption is not configured',
      );
    return key;
  }
  private encrypt(secret: string, userId: string) {
    const iv = randomBytes(12);
    const cipher = createCipheriv('aes-256-gcm', this.key(), iv);
    cipher.setAAD(Buffer.from(userId));
    const encrypted = Buffer.concat([
      cipher.update(secret, 'utf8'),
      cipher.final(),
    ]);
    return Buffer.concat([iv, cipher.getAuthTag(), encrypted]).toString(
      'base64',
    );
  }
  private decrypt(value: string, userId: string) {
    const raw = Buffer.from(value, 'base64');
    const cipher = createDecipheriv(
      'aes-256-gcm',
      this.key(),
      raw.subarray(0, 12),
    );
    cipher.setAAD(Buffer.from(userId));
    cipher.setAuthTag(raw.subarray(12, 28));
    return Buffer.concat([
      cipher.update(raw.subarray(28)),
      cipher.final(),
    ]).toString('utf8');
  }

  async authenticate(
    userId: string,
    device: DeviceInfo = defaultDevice,
    authMethod = 'password',
    expectedVersion?: number,
  ) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (user.status === UserStatus.SUSPENDED) throw new UnauthorizedException('Tài khoản đã bị tạm khóa');
    if (
      expectedVersion !== undefined &&
      expectedVersion !== user.sessionVersion
    )
      throw new UnauthorizedException(
        'Credentials changed. Please sign in again.',
      );
    if (!user.twoFactorEnabled) {
      return {
        ...(await this.sessions.create(
          userId,
          device,
          authMethod,
          false,
          user.sessionVersion,
        )),
        user: await this.publicUser(userId),
        message: 'Đăng nhập thành công',
      };
    }
    const challengeToken = randomBytes(32).toString('hex');
    await this.prisma.twoFactorChallenge.deleteMany({
      where: { expiresAt: { lt: new Date() } },
    });
    await this.prisma.twoFactorChallenge.create({
      data: {
        tokenHash: tokenHash(challengeToken),
        userId,
        userVersion: user.sessionVersion,
        deviceLabel: device.deviceLabel,
        userAgent: device.userAgent,
        authMethod,
        expiresAt: new Date(Date.now() + 5 * 60_000),
      },
    });
    return {
      requiresTwoFactor: true as const,
      challengeToken,
      expiresIn: 300,
      message: 'Nhập mã xác thực hai bước',
    };
  }

  private publicUser(userId: string) {
    return this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: {
        id: true,
        role: true,
        status: true,
        email: true,
        fullName: true,
        baseCurrency: true,
        onboardingCompleted: true,
        avatarUrl: true,
        language: true,
        emailVerified: true,
        createdAt: true,
      },
    });
  }

  private async failed(tx: Prisma.TransactionClient, user: User) {
    const result = await tx.user.update({
      where: { id: user.id },
      data: { mfaFailedAttempts: { increment: 1 } },
      select: { mfaFailedAttempts: true },
    });
    if (result.mfaFailedAttempts >= 5)
      await tx.user.update({
        where: { id: user.id },
        data: {
          mfaFailedAttempts: 0,
          mfaLockedUntil: new Date(Date.now() + 15 * 60_000),
        },
      });
  }

  private async factor(
    tx: Prisma.TransactionClient,
    user: User,
    input: string,
  ) {
    if (
      !user.twoFactorEnabled ||
      !user.twoFactorSecret ||
      (user.mfaLockedUntil && user.mfaLockedUntil > new Date())
    )
      return false;
    const code = input.trim();
    const step = /^\d{6}$/.test(code)
      ? matchingTotpStep(this.decrypt(user.twoFactorSecret, user.id), code)
      : null;
    let valid = false;
    if (step !== null) {
      valid =
        (
          await tx.user.updateMany({
            where: { id: user.id, lastTotpStep: { lt: step } },
            data: { lastTotpStep: step },
          })
        ).count === 1;
    } else if (/^[a-fA-F0-9-]{32,39}$/.test(code)) {
      valid =
        (
          await tx.twoFactorRecoveryCode.updateMany({
            where: {
              userId: user.id,
              codeHash: tokenHash(code.replace(/-/g, '').toLowerCase()),
              usedAt: null,
            },
            data: { usedAt: new Date() },
          })
        ).count === 1;
    }
    if (valid)
      await tx.user.update({
        where: { id: user.id },
        data: { mfaFailedAttempts: 0, mfaLockedUntil: null },
      });
    else await this.failed(tx, user);
    return valid;
  }

  async verifyChallenge(dto: TwoFactorChallengeDto) {
    const proof = await this.prisma.$transaction(async (tx) => {
      const challenge = await tx.twoFactorChallenge.findUnique({
        where: { tokenHash: tokenHash(dto.challengeToken) },
        include: { user: true },
      });
      if (
        !challenge ||
        challenge.user.status === UserStatus.SUSPENDED ||
        challenge.expiresAt <= new Date() ||
        challenge.userVersion !== challenge.user.sessionVersion ||
        !challenge.user.twoFactorEnabled
      )
        return null;
      if (!(await this.factor(tx, challenge.user, dto.code))) return null;
      const consumed = await tx.twoFactorChallenge.deleteMany({
        where: { tokenHash: challenge.tokenHash },
      });
      if (!consumed.count) return null;
      return challenge;
    });
    if (!proof)
      throw new UnauthorizedException(
        'Mã không hợp lệ, đã dùng, hết hạn hoặc tài khoản tạm khóa. Vui lòng thử lại sau.',
      );
    return {
      ...(await this.sessions.create(
        proof.userId,
        proof,
        proof.authMethod,
        true,
        proof.userVersion,
      )),
      user: await this.publicUser(proof.userId),
      message: 'Đăng nhập thành công',
    };
  }

  async status(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { twoFactorEnabled: true },
    });
    return {
      enabled: user.twoFactorEnabled,
      recoveryCodesRemaining: await this.prisma.twoFactorRecoveryCode.count({
        where: { userId, usedAt: null },
      }),
    };
  }

  private async firstFactor(user: User, sessionId: string, dto: IdentityDto) {
    if (user.password) {
      if (
        !dto.currentPassword ||
        !(await bcrypt.compare(dto.currentPassword, user.password))
      )
        throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    } else {
      const session = await this.prisma.authSession.findFirst({
        where: {
          id: sessionId,
          userId: user.id,
          revokedAt: null,
          authMethod: { in: ['apple', 'google'] },
          createdAt: { gt: new Date(Date.now() - 5 * 60_000) },
        },
      });
      if (!session)
        throw new UnauthorizedException(
          'Vui lòng đăng nhập lại bằng tài khoản Google hoặc Apple trước khi thay đổi bảo mật',
        );
    }
  }

  async startEnrollment(userId: string, sessionId: string, dto: IdentityDto) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (user.twoFactorEnabled)
      throw new BadRequestException('Xác thực hai bước đã được bật');
    await this.firstFactor(user, sessionId, dto);
    const secret = generateTotpSecret();
    await this.prisma.user.update({
      where: { id: userId },
      data: {
        pendingTwoFactorSecret: this.encrypt(secret, userId),
        pendingTwoFactorSessionId: sessionId,
        pendingTwoFactorExpiresAt: new Date(Date.now() + 10 * 60_000),
      },
    });
    return {
      secret,
      otpauthUrl: `otpauth://totp/${encodeURIComponent(`Finance Manager:${user.email}`)}?secret=${secret}&issuer=Finance%20Manager&algorithm=SHA1&digits=6&period=30`,
    };
  }

  private async replaceRecoveryCodes(
    tx: Prisma.TransactionClient,
    userId: string,
  ) {
    const codes = Array.from({ length: 10 }, () =>
      randomBytes(16).toString('hex'),
    );
    await tx.twoFactorRecoveryCode.deleteMany({ where: { userId } });
    await tx.twoFactorRecoveryCode.createMany({
      data: codes.map((code) => ({ userId, codeHash: tokenHash(code) })),
    });
    return codes.map((code) => code.match(/.{8}/g)!.join('-'));
  }

  async confirmEnrollment(userId: string, sessionId: string, code: string) {
    const recoveryCodes = await this.prisma.$transaction(async (tx) => {
      const user = await tx.user.findUniqueOrThrow({ where: { id: userId } });
      if (
        user.pendingTwoFactorSessionId !== sessionId ||
        user.twoFactorEnabled ||
        !user.pendingTwoFactorSecret ||
        !user.pendingTwoFactorExpiresAt ||
        user.pendingTwoFactorExpiresAt <= new Date()
      )
        return null;
      if (user.mfaLockedUntil && user.mfaLockedUntil > new Date()) return null;
      const step = matchingTotpStep(
        this.decrypt(user.pendingTwoFactorSecret, userId),
        code.trim(),
      );
      if (step === null) {
        await this.failed(tx, user);
        return null;
      }
      const updated = await tx.user.updateMany({
        where: {
          id: userId,
          twoFactorEnabled: false,
          pendingTwoFactorSecret: user.pendingTwoFactorSecret,
        },
        data: {
          twoFactorEnabled: true,
          twoFactorSecret: user.pendingTwoFactorSecret,
          pendingTwoFactorSecret: null,
          pendingTwoFactorSessionId: null,
          pendingTwoFactorExpiresAt: null,
          lastTotpStep: step,
          mfaFailedAttempts: 0,
          mfaLockedUntil: null,
          sessionVersion: { increment: 1 },
        },
      });
      if (!updated.count) return null;
      return this.replaceRecoveryCodes(tx, userId);
    });
    if (!recoveryCodes)
      throw new BadRequestException(
        'Mã không hợp lệ hoặc thiết lập đã hết hạn. Vui lòng thử lại sau.',
      );
    return {
      recoveryCodes,
      message: 'Đã bật xác thực hai bước. Lưu mã khôi phục và đăng nhập lại.',
    };
  }

  async changeTwoFactor(
    userId: string,
    sessionId: string,
    dto: IdentityDto,
    disable: boolean,
  ) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    await this.firstFactor(user, sessionId, dto);
    const result = await this.prisma.$transaction(async (tx) => {
      const current = await tx.user.findUniqueOrThrow({
        where: { id: userId },
      });
      if (
        !current.twoFactorEnabled ||
        current.sessionVersion !== user.sessionVersion
      )
        return null;
      // A recent full two-factor sign-in also proves possession, including the last recovery code.
      const recentProof = await tx.authSession.findFirst({
        where: {
          id: sessionId,
          userId,
          revokedAt: null,
          userVersion: current.sessionVersion,
          mfaVerifiedAt: { gt: new Date(Date.now() - 5 * 60_000) },
        },
      });
      if (
        !recentProof &&
        (!dto.code || !(await this.factor(tx, current, dto.code)))
      )
        return null;
      await tx.user.update({
        where: { id: userId },
        data: {
          sessionVersion: { increment: 1 },
          ...(disable
            ? {
                twoFactorEnabled: false,
                twoFactorSecret: null,
                pendingTwoFactorSecret: null,
                pendingTwoFactorSessionId: null,
                pendingTwoFactorExpiresAt: null,
                lastTotpStep: -1,
                mfaFailedAttempts: 0,
                mfaLockedUntil: null,
              }
            : {}),
        },
      });
      if (disable) {
        await tx.twoFactorRecoveryCode.deleteMany({ where: { userId } });
        return { message: 'Đã tắt xác thực hai bước. Vui lòng đăng nhập lại.' };
      }
      return {
        recoveryCodes: await this.replaceRecoveryCodes(tx, userId),
        message: 'Mã khôi phục đã được thay thế. Vui lòng đăng nhập lại.',
      };
    });
    if (!result)
      throw new UnauthorizedException(
        'Cần mã xác thực hợp lệ hoặc phiên đăng nhập hai bước trong 5 phút gần đây',
      );
    return result;
  }
}
