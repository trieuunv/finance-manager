import {
  BadRequestException,
  ConflictException,
  Injectable,
  ServiceUnavailableException,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtService } from '@nestjs/jwt';
import {
  createHash,
  createPublicKey,
  randomBytes,
  type JsonWebKey,
} from 'node:crypto';
import * as bcrypt from 'bcrypt';
import * as nodemailer from 'nodemailer';
import { PrismaService } from '../prisma/prisma.service';
import {
  AppleLoginDto,
  GoogleLoginDto,
  LinkGoogleDto,
  ChangePasswordDto,
  LinkAppleDto,
  UpdateProfileDto,
} from './dto/account.dto';
import { SecurityService } from './security.service';
import { DeviceInfo, defaultDevice } from './session.service';
import { ResetPasswordDto } from './dto/reset-password.dto';

export const profileSelect = {
  id: true,
  role: true,
  status: true,
  email: true,
  fullName: true,
  avatarUrl: true,
  baseCurrency: true,
  language: true,
  onboardingCompleted: true,
  emailVerified: true,
  createdAt: true,
} as const;
const digest = (value: string) =>
  createHash('sha256').update(value).digest('hex');

@Injectable()
export class AccountService {
  constructor(
    private prisma: PrismaService,
    private jwt: JwtService,
    private config: ConfigService,
    private security: SecurityService,
  ) {}

  private googleKeysCache: {
    keys: (JsonWebKey & { kid: string; alg: string })[];
    expiresAt: number;
  } | null = null;

  updateProfile(userId: string, dto: UpdateProfileDto) {
    return this.prisma.user.update({
      where: { id: userId },
      data: dto,
      select: profileSelect,
    });
  }

  private async sendEmail(email: string, subject: string, text: string) {
    const host = this.config.get<string>('SMTP_HOST');
    const from = this.config.get<string>('MAIL_FROM');
    if (!host || !from)
      throw new ServiceUnavailableException('Chưa cấu hình dịch vụ gửi email');
    const transport = nodemailer.createTransport({
      host,
      port: Number(this.config.get('SMTP_PORT') ?? 587),
      secure: this.config.get('SMTP_SECURE') === 'true',
      connectionTimeout: 10000,
      greetingTimeout: 10000,
      socketTimeout: 15000,
      auth: this.config.get('SMTP_USER')
        ? {
            user: this.config.get('SMTP_USER'),
            pass: this.config.get('SMTP_PASSWORD'),
          }
        : undefined,
    });
    await transport.sendMail({ from, to: email, subject, text });
  }

  async forgotPassword(email: string) {
    const result = {
      message:
        'Nếu email tồn tại trong hệ thống, mã khôi phục sẽ được gửi tới bạn.',
    };
    const user = await this.prisma.user.findUnique({
      where: { email: email.trim().toLowerCase() },
    });
    if (!user) return result;
    const recent = await this.prisma.passwordReset.findFirst({
      where: {
        email: user.email,
        createdAt: { gt: new Date(Date.now() - 60_000) },
      },
    });
    if (recent) return result;
    const token = randomBytes(32).toString('hex');
    const record = await this.prisma.passwordReset.create({
      data: {
        email: user.email,
        token: digest(token),
        expiresAt: new Date(Date.now() + 15 * 60_000),
      },
    });
    try {
      await this.sendEmail(
        user.email,
        'Finance Manager — Khôi phục mật khẩu',
        `Nhập mã sau để đặt lại mật khẩu (hết hạn sau 15 phút):\n\n${token}\n\nNếu bạn không yêu cầu, hãy bỏ qua email này.`,
      );
    } catch {
      await this.prisma.passwordReset.deleteMany({ where: { id: record.id } });
      // Keep the same public response for known/unknown addresses and SMTP failures.
    }
    return result;
  }

  async resetPassword(dto: ResetPasswordDto) {
    const password = await bcrypt.hash(dto.newPassword, 10);
    await this.prisma.$transaction(async (tx) => {
      const record = await tx.passwordReset.findUnique({
        where: { token: digest(dto.token) },
      });
      if (!record || record.expiresAt <= new Date())
        throw new BadRequestException(
          'Mã khôi phục không hợp lệ hoặc đã hết hạn',
        );
      const consumed = await tx.passwordReset.deleteMany({
        where: { id: record.id },
      });
      if (!consumed.count)
        throw new BadRequestException('Mã khôi phục đã được sử dụng');
      await tx.user.update({
        where: { email: record.email },
        data: {
          password,
          emailVerified: true,
          sessionVersion: { increment: 1 },
        },
      });
      await tx.passwordReset.deleteMany({ where: { email: record.email } });
    });
    return { message: 'Đặt lại mật khẩu thành công. Vui lòng đăng nhập lại.' };
  }

  async changePassword(userId: string, dto: ChangePasswordDto) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (
      !user.password ||
      !(await bcrypt.compare(dto.currentPassword, user.password))
    ) {
      throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    }
    const password = await bcrypt.hash(dto.newPassword, 10);
    await this.prisma.$transaction(async (tx) => {
      await tx.user.update({
        where: { id: userId },
        data: { password, sessionVersion: { increment: 1 } },
      });
      await tx.passwordReset.deleteMany({ where: { email: user.email } });
    });
    return { message: 'Đổi mật khẩu thành công' };
  }

  async requestVerification(userId: string, newEmail?: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    const email = (newEmail ?? user.email).trim().toLowerCase();
    if (email === user.email && user.emailVerified)
      return { message: 'Email đã được xác minh' };
    const existing = await this.prisma.user.findUnique({ where: { email } });
    if (existing && existing.id !== userId)
      throw new ConflictException('Email đã được sử dụng');
    const recent = await this.prisma.emailVerification.findFirst({
      where: { userId, createdAt: { gt: new Date(Date.now() - 60_000) } },
    });
    if (recent)
      throw new BadRequestException('Vui lòng chờ 60 giây trước khi gửi lại');
    const token = randomBytes(32).toString('hex');
    const record = await this.prisma.emailVerification.create({
      data: {
        userId,
        email,
        tokenHash: digest(token),
        expiresAt: new Date(Date.now() + 15 * 60_000),
      },
    });
    try {
      await this.sendEmail(
        email,
        'Finance Manager — Xác minh email',
        `Nhập mã sau trong phần Hồ sơ để xác minh email (hết hạn sau 15 phút):\n\n${token}\n\nNếu bạn không yêu cầu, hãy bỏ qua email này.`,
      );
    } catch {
      await this.prisma.emailVerification.delete({ where: { id: record.id } });
      throw new ServiceUnavailableException(
        'Không thể gửi email. Vui lòng thử lại sau',
      );
    }
    return { message: 'Đã gửi mã xác minh tới email của bạn' };
  }

  async verifyEmail(userId: string, token: string) {
    try {
      return await this.prisma.$transaction(async (tx) => {
        const record = await tx.emailVerification.findUnique({
          where: { tokenHash: digest(token) },
        });
        if (
          !record ||
          record.userId !== userId ||
          record.expiresAt <= new Date()
        )
          throw new BadRequestException(
            'Mã xác minh không hợp lệ hoặc đã hết hạn',
          );
        const consumed = await tx.emailVerification.deleteMany({
          where: { id: record.id },
        });
        if (!consumed.count)
          throw new BadRequestException('Mã xác minh đã được sử dụng');
        const previous = await tx.user.findUniqueOrThrow({
          where: { id: userId },
        });
        await tx.passwordReset.deleteMany({ where: { email: previous.email } });
        const user = await tx.user.update({
          where: { id: userId },
          data: {
            email: record.email,
            emailVerified: true,
            ...(record.email !== previous.email
              ? { sessionVersion: { increment: 1 } }
              : {}),
          },
          select: profileSelect,
        });
        await tx.emailVerification.deleteMany({ where: { userId } });
        return user;
      });
    } catch (error) {
      if ((error as { code?: string })?.code === 'P2002')
        throw new ConflictException('Email đã được sử dụng');
      throw error;
    }
  }

  async appleChallenge() {
    if (!this.config.get<string>('APPLE_CLIENT_ID'))
      throw new ServiceUnavailableException('Chưa cấu hình Apple Sign-In');
    const nonce = randomBytes(32).toString('hex');
    await this.prisma.appleChallenge.deleteMany({
      where: { expiresAt: { lt: new Date() } },
    });
    await this.prisma.appleChallenge.create({
      data: {
        nonceHash: digest(nonce),
        expiresAt: new Date(Date.now() + 5 * 60_000),
      },
    });
    return { nonce };
  }

  private async verifyApple(dto: AppleLoginDto) {
    const audience = this.config.get<string>('APPLE_CLIENT_ID');
    if (!audience)
      throw new ServiceUnavailableException('Chưa cấu hình Apple Sign-In');
    let claims: {
      sub: string;
      email?: string;
      email_verified?: boolean | string;
      nonce?: string;
    };
    try {
      const header = JSON.parse(
        Buffer.from(dto.identityToken.split('.')[0], 'base64url').toString(),
      ) as { alg?: unknown; kid?: unknown };
      if (header.alg !== 'RS256' || typeof header.kid !== 'string')
        throw new Error();
      const response = await fetch('https://appleid.apple.com/auth/keys', {
        signal: AbortSignal.timeout(5000),
      });
      if (!response.ok) throw new Error();
      const { keys } = (await response.json()) as {
        keys: (JsonWebKey & { kid: string; alg: string })[];
      };
      const key = keys.find((k) => k.kid === header.kid && k.alg === 'RS256');
      if (!key) throw new Error();
      const publicKey = createPublicKey({ key, format: 'jwk' }).export({
        type: 'spki',
        format: 'pem',
      });
      claims = await this.jwt.verifyAsync(dto.identityToken, {
        secret: publicKey,
        algorithms: ['RS256'],
        issuer: 'https://appleid.apple.com',
        audience,
      });
      if (!claims.sub || claims.nonce !== dto.nonce) throw new Error();
    } catch {
      throw new UnauthorizedException('Thông tin đăng nhập Apple không hợp lệ');
    }
    const consumed = await this.prisma.appleChallenge.deleteMany({
      where: { nonceHash: digest(dto.nonce), expiresAt: { gt: new Date() } },
    });
    if (!consumed.count)
      throw new UnauthorizedException(
        'Phiên Apple đã hết hạn hoặc đã được sử dụng',
      );
    return claims;
  }

  async verifyDeletionIdentity(userId: string, dto: AppleLoginDto) {
    const claims = await this.verifyApple(dto);
    const user = await this.prisma.user.findUniqueOrThrow({ where: { id: userId }, select: { appleSubject: true } });
    if (!user.appleSubject || user.appleSubject !== claims.sub)
      throw new UnauthorizedException('Apple ID không khớp với tài khoản này');
  }

  async verifyGoogleDeletionIdentity(userId: string, dto: GoogleLoginDto) {
    const claims = await this.verifyGoogle(dto);
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
      select: { googleSubject: true },
    });
    if (!user.googleSubject || user.googleSubject !== claims.sub)
      throw new UnauthorizedException(
        'Google ID không khớp với tài khoản này',
      );
  }

  async signInMethods(userId: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    return {
      password: !!user.password,
      apple: !!user.appleSubject,
      google: !!user.googleSubject,
    };
  }

  private async verifyGoogle(dto: GoogleLoginDto) {
    const audience = this.config.get<string>('GOOGLE_CLIENT_ID');
    if (!audience)
      throw new ServiceUnavailableException('Chưa cấu hình Google Sign-In');
    let header: { alg?: unknown; kid?: unknown };
    try {
      header = JSON.parse(
        Buffer.from(dto.idToken.split('.')[0], 'base64url').toString(),
      ) as { alg?: unknown; kid?: unknown };
    } catch {
      throw new UnauthorizedException(
        'Thông tin đăng nhập Google không hợp lệ',
      );
    }
    if (header.alg !== 'RS256' || typeof header.kid !== 'string')
      throw new UnauthorizedException('Thông tin đăng nhập Google không hợp lệ');

    let keys = this.googleKeysCache;
    if (!keys || keys.expiresAt <= Date.now()) {
      try {
        const response = await fetch(
          'https://www.googleapis.com/oauth2/v3/certs',
          { signal: AbortSignal.timeout(5000) },
        );
        if (!response.ok) throw new Error('Google keys request failed');
        const body = (await response.json()) as {
          keys?: (JsonWebKey & { kid: string; alg: string })[];
        };
        if (!Array.isArray(body.keys)) throw new Error('Invalid Google keys');
        const maxAge = Number(
          response.headers.get('cache-control')?.match(/max-age=(\d+)/)?.[1],
        );
        keys = {
          keys: body.keys,
          expiresAt: Date.now() + (Number.isFinite(maxAge) && maxAge > 0
            ? Math.min(maxAge, 21600) * 1000
            : 300_000),
        };
        this.googleKeysCache = keys;
      } catch {
        throw new ServiceUnavailableException(
          'Không thể xác minh với Google lúc này. Vui lòng thử lại.',
        );
      }
    }
    const jwk = keys.keys.find((key) => key.kid === header.kid && key.alg === 'RS256');
    if (!jwk)
      throw new UnauthorizedException('Thông tin đăng nhập Google không hợp lệ');

    let claims: {
      sub: string;
      email?: string;
      email_verified?: boolean | string;
      name?: string;
      picture?: string;
    };
    try {
      const publicKey = createPublicKey({ key: jwk, format: 'jwk' }).export({
        type: 'spki',
        format: 'pem',
      });
      claims = await this.jwt.verifyAsync(dto.idToken, {
        secret: publicKey,
        algorithms: ['RS256'],
        issuer: ['accounts.google.com', 'https://accounts.google.com'],
        audience,
      });
    } catch {
      throw new UnauthorizedException(
        'Thông tin đăng nhập Google không hợp lệ',
      );
    }
    if (
      !claims.sub ||
      !claims.email ||
      ![true, 'true'].includes(claims.email_verified!)
    )
      throw new UnauthorizedException(
        'Google chưa xác minh email của tài khoản này',
      );
    return claims;
  }

  async googleLogin(dto: GoogleLoginDto, device: DeviceInfo = defaultDevice) {
    const claims = await this.verifyGoogle(dto);
    let user = await this.prisma.user.findUnique({
      where: { googleSubject: claims.sub },
      select: profileSelect,
    });
    if (!user) {
      try {
        user = await this.prisma.user.create({
          data: {
            googleSubject: claims.sub,
            email: claims.email!.toLowerCase(),
            emailVerified: true,
            fullName:
              claims.name?.trim() || dto.fullName?.trim() || 'Người dùng Google',
            avatarUrl: claims.picture,
            wallets: {
              create: {
                name: 'Ví Tiền Mặt',
                type: 'CASH',
                balance: 0,
                currency: 'VND',
              },
            },
          },
          select: profileSelect,
        });
      } catch (error) {
        if ((error as { code?: string })?.code === 'P2002')
          throw new ConflictException(
            'Tài khoản đã tồn tại. Vui lòng đăng nhập bằng phương thức ban đầu',
          );
        throw error;
      }
    }
    return this.security.authenticate(user.id, device, 'google');
  }

  async linkGoogle(userId: string, dto: LinkGoogleDto) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (
      !user.password ||
      !(await bcrypt.compare(dto.currentPassword, user.password))
    )
      throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    const claims = await this.verifyGoogle(dto);
    if (user.googleSubject && user.googleSubject !== claims.sub)
      throw new ConflictException(
        'Vui lòng gỡ Google hiện tại trước khi liên kết tài khoản khác',
      );
    try {
      await this.prisma.user.update({
        where: { id: userId },
        data: { googleSubject: claims.sub, sessionVersion: { increment: 1 } },
      });
    } catch (error) {
      if ((error as { code?: string })?.code === 'P2002')
        throw new ConflictException(
          'Tài khoản Google đã được liên kết với người dùng khác',
        );
      throw error;
    }
    return { message: 'Liên kết Google thành công. Vui lòng đăng nhập lại.' };
  }

  async unlinkGoogle(userId: string, currentPassword: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (!user.password)
      throw new BadRequestException(
        'Không thể gỡ phương thức đăng nhập cuối cùng. Hãy tạo mật khẩu qua email khôi phục trước',
      );
    if (!(await bcrypt.compare(currentPassword, user.password)))
      throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    await this.prisma.user.update({
      where: { id: userId },
      data: { googleSubject: null, sessionVersion: { increment: 1 } },
    });
    return { message: 'Đã gỡ Google. Vui lòng đăng nhập lại.' };
  }

  async linkApple(userId: string, dto: LinkAppleDto) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (
      !user.password ||
      !(await bcrypt.compare(dto.currentPassword, user.password))
    )
      throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    const claims = await this.verifyApple(dto);
    if (user.appleSubject && user.appleSubject !== claims.sub)
      throw new ConflictException(
        'Vui lòng gỡ Apple hiện tại trước khi liên kết tài khoản khác',
      );
    try {
      await this.prisma.user.update({
        where: { id: userId },
        data: { appleSubject: claims.sub, sessionVersion: { increment: 1 } },
      });
    } catch (error) {
      if ((error as { code?: string })?.code === 'P2002')
        throw new ConflictException(
          'Tài khoản Apple đã được liên kết với người dùng khác',
        );
      throw error;
    }
    return { message: 'Liên kết Apple thành công. Vui lòng đăng nhập lại.' };
  }

  async unlinkApple(userId: string, currentPassword: string) {
    const user = await this.prisma.user.findUniqueOrThrow({
      where: { id: userId },
    });
    if (!user.password)
      throw new BadRequestException(
        'Không thể gỡ phương thức đăng nhập cuối cùng. Hãy tạo mật khẩu qua email khôi phục trước',
      );
    if (!(await bcrypt.compare(currentPassword, user.password)))
      throw new UnauthorizedException('Mật khẩu hiện tại không chính xác');
    await this.prisma.user.update({
      where: { id: userId },
      data: { appleSubject: null, sessionVersion: { increment: 1 } },
    });
    return { message: 'Đã gỡ Apple. Vui lòng đăng nhập lại.' };
  }

  async appleLogin(dto: AppleLoginDto, device: DeviceInfo = defaultDevice) {
    const claims = await this.verifyApple(dto);
    let user = await this.prisma.user.findUnique({
      where: { appleSubject: claims.sub },
      select: profileSelect,
    });
    if (!user) {
      if (!claims.email || ![true, 'true'].includes(claims.email_verified!))
        throw new UnauthorizedException('Apple chưa xác minh email');
      // Never link accounts by email alone: an existing account must remain under its original credentials.
      try {
        user = await this.prisma.user.create({
          data: {
            appleSubject: claims.sub,
            email: claims.email.toLowerCase(),
            emailVerified: true,
            fullName: dto.fullName?.trim() || 'Người dùng Apple',
            wallets: {
              create: {
                name: 'Ví Tiền Mặt',
                type: 'CASH',
                balance: 0,
                currency: 'VND',
              },
            },
          },
          select: profileSelect,
        });
      } catch (error) {
        if ((error as { code?: string })?.code === 'P2002')
          throw new ConflictException(
            'Tài khoản đã tồn tại. Vui lòng đăng nhập bằng phương thức ban đầu',
          );
        throw error;
      }
    }
    return this.security.authenticate(user.id, device, 'apple');
  }
}
