import { Body, Controller, Get, Post, Query, UseGuards } from '@nestjs/common';
import { ExchangeRatesService } from './exchange-rates.service';
import { UpsertExchangeRateDto } from './dto/upsert-exchange-rate.dto';
import { ConvertQueryDto } from './dto/convert-query.dto';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { AdminGuard } from '../common/guards/admin.guard';
import {
  type AuthUser,
  CurrentUser,
} from '../common/decorators/current-user.decorator';
import { PermissionsGuard } from '../common/guards/permissions.guard';
import { Permission, RequirePermissions } from '../common/security/permissions';

@Controller('exchange-rates')
@UseGuards(JwtAuthGuard)
export class ExchangeRatesController {
  constructor(private readonly service: ExchangeRatesService) {}

  @Get()
  list(@Query('from') from?: string, @Query('to') to?: string) {
    return this.service.list(from, to);
  }

  @Get('convert')
  async convert(@Query() query: ConvertQueryDto) {
    const quote = await this.service.quote(
      query.amount,
      query.from,
      query.to,
      query.date ? new Date(query.date) : undefined,
    );
    return { success: true, data: { ...query, ...quote, result: quote?.result ?? null } };
  }

  /** Global rates require a current database-backed administrative role. */
  @Post()
  @UseGuards(AdminGuard, PermissionsGuard)
  @RequirePermissions(Permission.RatesManage)
  upsert(@CurrentUser() actor: AuthUser, @Body() dto: UpsertExchangeRateDto) {
    return this.service.upsert(dto, actor);
  }
}
