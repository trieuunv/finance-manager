import {
  Body,
  Controller,
  Get,
  HttpCode,
  HttpStatus,
  Patch,
  Post,
  UseGuards,
} from '@nestjs/common';
import { AccountService } from './account.service';
import {
  AppleLoginDto,
  LinkAppleDto,
  UnlinkAppleDto,
  ChangeEmailDto,
  ChangePasswordDto,
  UpdateProfileDto,
  VerifyEmailDto,
} from './dto/account.dto';
import { AuthService } from './auth.service';
import { RegisterDto } from './dto/register.dto';
import { LoginDto } from './dto/login.dto';
import { ForgotPasswordDto } from './dto/forgot-password.dto';
import { ResetPasswordDto } from './dto/reset-password.dto';
import { JwtAuthGuard } from './guards/jwt-auth.guard';
import { CurrentUser } from '../common/decorators/current-user.decorator';

@Controller('auth')
export class AuthController {
  constructor(
    private readonly authService: AuthService,
    private readonly accountService: AccountService,
  ) {}

  @Post('register')
  async register(@Body() dto: RegisterDto) {
    const result = await this.authService.register(dto);
    let emailVerificationSent = false;
    try {
      await this.accountService.requestVerification(result.user.id);
      emailVerificationSent = true;
    } catch {
      // Registration remains usable if SMTP is temporarily unavailable. The profile offers retry.
    }
    return { ...result, emailVerificationSent };
  }

  @Post('login')
  @HttpCode(HttpStatus.OK)
  async login(@Body() dto: LoginDto) {
    return this.authService.login(dto);
  }

  @Post('forgot-password')
  @HttpCode(HttpStatus.OK)
  async forgotPassword(@Body() dto: ForgotPasswordDto) {
    return this.authService.forgotPassword(dto);
  }

  @Post('reset-password')
  @HttpCode(HttpStatus.OK)
  async resetPassword(@Body() dto: ResetPasswordDto) {
    return this.authService.resetPassword(dto);
  }

  @Patch('me')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  updateProfile(@CurrentUser('id') id: string, @Body() dto: UpdateProfileDto) {
    return this.accountService.updateProfile(id, dto);
  }

  @Post('change-password')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  changePassword(
    @CurrentUser('id') id: string,
    @Body() dto: ChangePasswordDto,
  ) {
    return this.accountService.changePassword(id, dto);
  }

  @Post('change-email')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  changeEmail(@CurrentUser('id') id: string, @Body() dto: ChangeEmailDto) {
    return this.accountService.requestVerification(id, dto.email);
  }

  @Post('verify-email')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  verifyEmail(@CurrentUser('id') id: string, @Body() dto: VerifyEmailDto) {
    return this.accountService.verifyEmail(id, dto.token);
  }

  @Post('email-verification')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  requestVerification(@CurrentUser('id') id: string) {
    return this.accountService.requestVerification(id);
  }

  @Post('apple/challenge')
  @HttpCode(HttpStatus.OK)
  appleChallenge() {
    return this.accountService.appleChallenge();
  }

  @Post('apple')
  @HttpCode(HttpStatus.OK)
  appleLogin(@Body() dto: AppleLoginDto) {
    return this.accountService.appleLogin(dto);
  }

  @Get('sign-in-methods')
  @UseGuards(JwtAuthGuard)
  signInMethods(@CurrentUser('id') id: string) {
    return this.accountService.signInMethods(id);
  }

  @Post('apple/link')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  linkApple(@CurrentUser('id') id: string, @Body() dto: LinkAppleDto) {
    return this.accountService.linkApple(id, dto);
  }

  @Post('apple/unlink')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  unlinkApple(@CurrentUser('id') id: string, @Body() dto: UnlinkAppleDto) {
    return this.accountService.unlinkApple(id, dto.currentPassword);
  }

  @Get('me')
  @UseGuards(JwtAuthGuard)
  async getMe(@CurrentUser('id') userId: string) {
    return this.authService.getMe(userId);
  }
}
