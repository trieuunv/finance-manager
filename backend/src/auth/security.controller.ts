import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  HttpStatus,
  Param,
  Post,
  Req,
  Res,
  UseGuards,
} from '@nestjs/common';
import type { Request, Response } from 'express';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import { JwtAuthGuard } from './guards/jwt-auth.guard';
import { SessionService } from './session.service';
import { SessionTransport } from './session-transport.service';
import { SecurityService } from './security.service';
import {
  ConfirmEnrollmentDto,
  IdentityDto,
  RefreshDto,
  TwoFactorChallengeDto,
} from './dto/security.dto';

@Controller('auth')
export class SecurityController {
  constructor(
    private sessions: SessionService,
    private security: SecurityService,
    private transport: SessionTransport,
  ) {}

  @Post('refresh')
  @HttpCode(HttpStatus.OK)
  async refresh(
    @Req() req: Request,
    @Res({ passthrough: true }) res: Response,
    @Body() dto: RefreshDto,
  ) {
    const token = this.transport.refreshToken(req, dto.refreshToken);
    try {
      return this.transport.deliver(
        await this.sessions.refresh(token),
        req,
        res,
      );
    } catch (error) {
      this.transport.clear(res);
      throw error;
    }
  }

  @Post('logout')
  @HttpCode(HttpStatus.OK)
  async logout(
    @Req() req: Request,
    @Res({ passthrough: true }) res: Response,
    @Body() dto: RefreshDto,
  ) {
    const result = await this.sessions.logoutRefresh(
      this.transport.refreshToken(req, dto.refreshToken),
    );
    this.transport.clear(res);
    return result;
  }

  @Get('sessions')
  @UseGuards(JwtAuthGuard)
  list(@CurrentUser('id') id: string, @CurrentUser('sessionId') sid: string) {
    return this.sessions.list(id, sid);
  }

  @Delete('sessions/:sessionId')
  @UseGuards(JwtAuthGuard)
  revoke(@CurrentUser('id') id: string, @Param('sessionId') sid: string) {
    return this.sessions.revoke(id, sid);
  }

  @Post('sessions/revoke-all')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  async revokeAll(
    @CurrentUser('id') id: string,
    @Res({ passthrough: true }) res: Response,
  ) {
    const result = await this.sessions.revokeAll(id);
    this.transport.clear(res);
    return result;
  }

  @Post('2fa/challenge')
  @HttpCode(HttpStatus.OK)
  async challenge(
    @Body() dto: TwoFactorChallengeDto,
    @Req() req: Request,
    @Res({ passthrough: true }) res: Response,
  ) {
    this.transport.device(req);
    return this.transport.deliver(
      await this.security.verifyChallenge(dto),
      req,
      res,
    );
  }

  @Get('2fa')
  @UseGuards(JwtAuthGuard)
  status(@CurrentUser('id') id: string) {
    return this.security.status(id);
  }

  @Post('2fa/enroll')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  enroll(
    @CurrentUser('id') id: string,
    @CurrentUser('sessionId') sid: string,
    @Body() dto: IdentityDto,
  ) {
    return this.security.startEnrollment(id, sid, dto);
  }

  @Post('2fa/confirm')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  confirm(
    @CurrentUser('id') id: string,
    @CurrentUser('sessionId') sid: string,
    @Body() dto: ConfirmEnrollmentDto,
  ) {
    return this.security.confirmEnrollment(id, sid, dto.code);
  }

  @Post('2fa/disable')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  disable(
    @CurrentUser('id') id: string,
    @CurrentUser('sessionId') sid: string,
    @Body() dto: IdentityDto,
  ) {
    return this.security.changeTwoFactor(id, sid, dto, true);
  }

  @Post('2fa/recovery-codes')
  @HttpCode(HttpStatus.OK)
  @UseGuards(JwtAuthGuard)
  recoveryCodes(
    @CurrentUser('id') id: string,
    @CurrentUser('sessionId') sid: string,
    @Body() dto: IdentityDto,
  ) {
    return this.security.changeTwoFactor(id, sid, dto, false);
  }
}
