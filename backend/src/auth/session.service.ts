import { Injectable, UnauthorizedException } from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import { createHash, randomBytes } from 'node:crypto';
import { PrismaService } from '../prisma/prisma.service';
import { UserStatus } from '@prisma/client';

export const tokenHash = (token: string) =>
  createHash('sha256').update(token).digest('hex');
export interface DeviceInfo {
  deviceLabel: string;
  userAgent: string;
}
export const defaultDevice: DeviceInfo = {
  deviceLabel: 'Unknown device',
  userAgent: '',
};
export const ACCESS_SECONDS = 15 * 60;
export const SESSION_SECONDS = 30 * 24 * 60 * 60;

@Injectable()
export class SessionService {
  constructor(
    private prisma: PrismaService,
    private jwt: JwtService,
  ) {}

  private accessToken(session: {
    id: string;
    userId: string;
    userVersion: number;
  }) {
    return this.jwt.sign(
      {
        sub: session.userId,
        sid: session.id,
        version: session.userVersion,
        purpose: 'access',
      },
      { expiresIn: ACCESS_SECONDS },
    );
  }

  async create(
    userId: string,
    device: DeviceInfo = defaultDevice,
    authMethod = 'password',
    mfaVerified = false,
    expectedVersion?: number,
  ) {
    const refreshToken = randomBytes(32).toString('hex');
    const session = await this.prisma.$transaction(async (tx) => {
      const user = await tx.user.findUniqueOrThrow({
        where: { id: userId },
        select: { sessionVersion: true, twoFactorEnabled: true, status: true },
      });
      if (user.status === UserStatus.SUSPENDED) throw new UnauthorizedException('Tài khoản đã bị tạm khóa');
      if (
        expectedVersion !== undefined &&
        expectedVersion !== user.sessionVersion
      )
        throw new UnauthorizedException(
          'Credentials changed. Please sign in again.',
        );
      if (user.twoFactorEnabled && !mfaVerified)
        throw new UnauthorizedException('Two-factor authentication required');
      return tx.authSession.create({
        data: {
          userId,
          userVersion: user.sessionVersion,
          deviceLabel: device.deviceLabel.slice(0, 100),
          userAgent: device.userAgent.slice(0, 256),
          authMethod,
          mfaVerifiedAt: mfaVerified ? new Date() : null,
          expiresAt: new Date(Date.now() + SESSION_SECONDS * 1000),
          refreshTokens: { create: { tokenHash: tokenHash(refreshToken) } },
        },
      });
    });
    return {
      accessToken: this.accessToken(session),
      refreshToken,
      expiresIn: ACCESS_SECONDS,
      sessionId: session.id,
    };
  }

  async refresh(token: string) {
    const nextToken = randomBytes(32).toString('hex');
    // Return failure from the transaction so replay revocation is committed before throwing.
    const session = await this.prisma.$transaction(async (tx) => {
      const record = await tx.sessionRefreshToken.findUnique({
        where: { tokenHash: tokenHash(token) },
        include: { session: { include: { user: true } } },
      });
      if (!record) return null;
      const current = record.session;
      if (
        current.revokedAt ||
        current.user.status === UserStatus.SUSPENDED ||
        current.expiresAt <= new Date() ||
        current.userVersion !== current.user.sessionVersion ||
        (current.user.twoFactorEnabled && !current.mfaVerifiedAt)
      )
        return null;
      const consumed = await tx.sessionRefreshToken.updateMany({
        where: { id: record.id, consumedAt: null },
        data: { consumedAt: new Date() },
      });
      if (!consumed.count) {
        await tx.authSession.update({
          where: { id: current.id },
          data: { revokedAt: new Date() },
        });
        await tx.notificationDevice.updateMany({ where: { sessionId: current.id }, data: { enabled: false, token: null, localEventKeys: [] } });
        return null;
      }
      await tx.sessionRefreshToken.create({
        data: { sessionId: current.id, tokenHash: tokenHash(nextToken) },
      });
      return tx.authSession.update({
        where: { id: current.id },
        data: { lastSeenAt: new Date() },
      });
    });
    if (!session)
      throw new UnauthorizedException(
        'Session expired or revoked. Please sign in again.',
      );
    return {
      accessToken: this.accessToken(session),
      refreshToken: nextToken,
      expiresIn: ACCESS_SECONDS,
      sessionId: session.id,
    };
  }

  async list(userId: string, currentSessionId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { sessionVersion: true },
    });
    const sessions = await this.prisma.authSession.findMany({
      where: {
        userId,
        userVersion: user.sessionVersion,
        revokedAt: null,
        expiresAt: { gt: new Date() },
      },
      orderBy: { lastSeenAt: 'desc' },
      select: {
        id: true,
        deviceLabel: true,
        userAgent: true,
        createdAt: true,
        lastSeenAt: true,
        expiresAt: true,
        authMethod: true,
      },
    });
    return sessions.map((s) => ({ ...s, current: s.id === currentSessionId }));
  }

  async revoke(userId: string, sessionId: string) {
    // An unknown or foreign ID reveals no device metadata and never affects another user's session.
    await this.prisma.$transaction(async tx => {
      await tx.authSession.updateMany({ where: { id: sessionId, userId, revokedAt: null }, data: { revokedAt: new Date() } });
      await tx.notificationDevice.updateMany({ where: { session: { userId }, sessionId }, data: { enabled: false, token: null, localEventKeys: [] } });
    });
    return { message: 'Session revoked' };
  }

  async revokeAll(userId: string) {
    await this.prisma.$transaction(async (tx) => {
      await tx.user.update({
        where: { id: userId },
        data: { sessionVersion: { increment: 1 } },
      });
      await tx.authSession.updateMany({
        where: { userId, revokedAt: null },
        data: { revokedAt: new Date() },
      });
      await tx.notificationDevice.updateMany({ where: { userId }, data: { enabled: false, token: null, localEventKeys: [] } });
    });
    return { message: 'All sessions revoked. Please sign in again.' };
  }

  async logoutRefresh(token: string) {
    const record = await this.prisma.sessionRefreshToken.findUnique({
      where: { tokenHash: tokenHash(token) },
      select: { sessionId: true },
    });
    if (record)
      await this.prisma.$transaction(async tx => {
        await tx.authSession.updateMany({ where: { id: record.sessionId, revokedAt: null }, data: { revokedAt: new Date() } });
        await tx.notificationDevice.updateMany({ where: { sessionId: record.sessionId }, data: { enabled: false, token: null, localEventKeys: [] } });
      });
    return { message: 'Signed out' };
  }
}
