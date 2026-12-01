import {
  ConflictException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from '@nestjs/common';
import { JwtService } from '@nestjs/jwt';
import * as bcrypt from 'bcrypt';
import { PrismaService } from '../prisma/prisma.service';
import { RegisterDto } from './dto/register.dto';
import { LoginDto } from './dto/login.dto';
import { ForgotPasswordDto } from './dto/forgot-password.dto';
import { AccountService, profileSelect } from './account.service';
import { ResetPasswordDto } from './dto/reset-password.dto';

@Injectable()
export class AuthService {
  constructor(
    private prisma: PrismaService,
    private jwtService: JwtService,
    private accounts: AccountService,
  ) {}

  async register(dto: RegisterDto) {
    const existingUser = await this.prisma.user.findUnique({
      where: { email: dto.email.toLowerCase() },
    });

    if (existingUser) {
      throw new ConflictException(
        'Email này đã được sử dụng. Vui lòng chọn email khác hoặc đăng nhập.',
      );
    }

    const hashedPassword = await bcrypt.hash(dto.password, 10);

    const user = await this.prisma.user.create({
      data: {
        email: dto.email.toLowerCase(),
        password: hashedPassword,
        fullName: dto.fullName,
        baseCurrency: dto.baseCurrency || 'VND',
        wallets: {
          create: {
            name: 'Ví Tiền Mặt',
            type: 'CASH',
            balance: 0.0,
            currency: dto.baseCurrency || 'VND',
          },
        },
      },
      select: {
        ...profileSelect,
      },
    });

    const token = this.generateToken(user.id, user.email, 0);

    return {
      message: 'Đăng ký tài khoản thành công',
      user,
      accessToken: token,
    };
  }

  async login(dto: LoginDto) {
    const user = await this.prisma.user.findUnique({
      where: { email: dto.email.toLowerCase() },
    });

    if (!user || !user.password) {
      throw new UnauthorizedException('Email hoặc mật khẩu không chính xác');
    }

    const isPasswordValid = await bcrypt.compare(dto.password, user.password);
    if (!isPasswordValid) {
      throw new UnauthorizedException('Email hoặc mật khẩu không chính xác');
    }

    const token = this.generateToken(user.id, user.email, user.sessionVersion);

    const userWithoutPassword = {
      id: user.id,
      email: user.email,
      fullName: user.fullName,
      baseCurrency: user.baseCurrency,
      language: user.language,
      avatarUrl: user.avatarUrl,
      emailVerified: user.emailVerified,
      createdAt: user.createdAt,
    };

    return {
      message: 'Đăng nhập thành công',
      user: userWithoutPassword,
      accessToken: token,
    };
  }

  async forgotPassword(dto: ForgotPasswordDto) {
    return this.accounts.forgotPassword(dto.email);
  }

  async resetPassword(dto: ResetPasswordDto) {
    return this.accounts.resetPassword(dto);
  }

  async getMe(userId: string) {
    const user = await this.prisma.user.findUnique({
      where: { id: userId },
      select: {
        ...profileSelect,
        wallets: true,
      },
    });

    if (!user) {
      throw new NotFoundException('Không tìm thấy thông tin tài khoản');
    }

    return user;
  }

  private generateToken(
    userId: string,
    email: string,
    version: number,
  ): string {
    return this.jwtService.sign({
      sub: userId,
      version,
      email,
    });
  }
}
