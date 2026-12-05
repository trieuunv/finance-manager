import { Injectable, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { PassportStrategy } from '@nestjs/passport';
import { ExtractJwt, Strategy } from 'passport-jwt';
import { PrismaService } from '../../prisma/prisma.service';
import { UserStatus } from '@prisma/client';

export interface JwtPayload {
  sub: string;
  sid?: string;
  purpose?: string;
  version?: number;
  email?: string;
}

@Injectable()
export class JwtStrategy extends PassportStrategy(Strategy, 'jwt') {
  constructor(
    private prisma: PrismaService,
    config: ConfigService,
  ) {
    super({
      jwtFromRequest: ExtractJwt.fromAuthHeaderAsBearerToken(),
      ignoreExpiration: false,
      algorithms: ['HS256'],
      secretOrKey: config.getOrThrow<string>('JWT_SECRET'),
    });
  }

  async validate(payload: JwtPayload) {
    if (payload.purpose !== 'access' || !payload.sid)
      throw new UnauthorizedException('Please sign in again');
    const session = await this.prisma.authSession.findUnique({
      where: { id: payload.sid },
    });
    if (
      !session ||
      session.userId !== payload.sub ||
      session.revokedAt ||
      session.expiresAt <= new Date() ||
      session.userVersion !== payload.version
    )
      throw new UnauthorizedException('Session expired or revoked');
    const user = await this.prisma.user.findUnique({
      where: { id: payload.sub },
      select: {
        id: true,
        role: true,
        status: true,
        sessionVersion: true,
        emailVerified: true,
        twoFactorEnabled: true,
        email: true,
        fullName: true,
        baseCurrency: true,
        createdAt: true,
      },
    });

    if (
      !user ||
      user.status === UserStatus.SUSPENDED ||
      user.sessionVersion !== payload.version ||
      (user.twoFactorEnabled && !session.mfaVerifiedAt)
    ) {
      throw new UnauthorizedException(
        'Người dùng không tồn tại hoặc phiên đăng nhập đã hết hạn',
      );
    }

    await this.prisma.authSession.updateMany({
      where: {
        id: session.id,
        revokedAt: null,
        lastSeenAt: { lt: new Date(Date.now() - 60_000) },
      },
      data: { lastSeenAt: new Date() },
    });
    return { ...user, sessionId: session.id };
  }
}
