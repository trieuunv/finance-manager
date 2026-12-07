import {
  applyDecorators,
  Body,
  Controller,
  Get,
  Header,
  Param,
  Patch,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import {
  type AuthUser,
  CurrentUser,
} from '../common/decorators/current-user.decorator';
import { AdminGuard } from '../common/guards/admin.guard';
import { PermissionsGuard } from '../common/guards/permissions.guard';
import { Permission, RequirePermissions } from '../common/security/permissions';
import { AdminService } from './admin.service';
import { RequestsService } from '../requests/requests.service';
import {
  RequestsQueryDto,
  UpdateRequestDto,
} from '../requests/dto/request.dto';
import { AdminMonitoringService } from './admin-monitoring.service';
import { ExchangeRatesService } from '../exchange-rates/exchange-rates.service';
import {
  AdminReasonDto,
  AuditQueryDto,
  ChangeRoleDto,
  ChangeStatusDto,
  CreateSystemCategoryDto,
  UpdateSystemCategoryDto,
  UsersQueryDto,
  UpdateAdminUserDto,
  OperationsQueryDto,
  SystemCategoriesQueryDto,
  AdminRatesQueryDto,
  UpsertAdminRateDto,
  MonitoringQueryDto,
  RecurringMonitorQueryDto,
} from './dto/admin.dto';

const AdminEndpoint = (permission: Permission) =>
  applyDecorators(
    RequirePermissions(permission),
    Header('Cache-Control', 'no-store'),
  );

@Controller('admin')
@UseGuards(JwtAuthGuard, AdminGuard, PermissionsGuard)
export class AdminController {
  constructor(
    private readonly admin: AdminService,
    private readonly rates: ExchangeRatesService,
    private readonly monitoring: AdminMonitoringService,
    private readonly requests: RequestsService,
  ) {}

  @Get('me')
  @AdminEndpoint(Permission.OverviewRead)
  me(@CurrentUser() actor: AuthUser) {
    return this.admin.me(actor);
  }

  @Get('overview')
  @AdminEndpoint(Permission.OverviewRead)
  overview() {
    return this.admin.overview();
  }

  @Get('operations')
  @AdminEndpoint(Permission.OverviewRead)
  operations(@Query() query: OperationsQueryDto) {
    return this.admin.operations(query.days);
  }

  @Get('users')
  @AdminEndpoint(Permission.UsersRead)
  users(@Query() query: UsersQueryDto) {
    return this.admin.users(query);
  }

  @Get('requests')
  @AdminEndpoint(Permission.RequestsRead)
  requestsList(
    @CurrentUser() actor: AuthUser,
    @Query() query: RequestsQueryDto,
  ) {
    return this.requests.list(actor, query, true);
  }

  @Get('requests/:id')
  @AdminEndpoint(Permission.RequestsRead)
  requestDetail(@CurrentUser() actor: AuthUser, @Param('id') id: string) {
    return this.requests.detail(actor, id, true);
  }

  @Patch('requests/:id')
  @AdminEndpoint(Permission.RequestsManage)
  updateRequest(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: UpdateRequestDto,
  ) {
    return this.requests.update(actor, id, dto);
  }

  @Get('monitoring')
  @AdminEndpoint(Permission.MonitoringRead)
  monitoringSummary(@Query() query: MonitoringQueryDto) {
    return this.monitoring.summary(query);
  }

  @Get('monitoring/runs')
  @AdminEndpoint(Permission.MonitoringRead)
  monitoringRuns(@Query() query: MonitoringQueryDto) {
    return this.monitoring.runs(query);
  }

  @Get('monitoring/recurring')
  @AdminEndpoint(Permission.MonitoringRead)
  monitoringRecurring(@Query() query: RecurringMonitorQueryDto) {
    return this.monitoring.recurring(query);
  }

  @Get('monitoring/deliveries')
  @AdminEndpoint(Permission.MonitoringRead)
  monitoringDeliveries(@Query() query: MonitoringQueryDto) {
    return this.monitoring.deliveries(query);
  }

  @Get('users/:id')
  @AdminEndpoint(Permission.UsersRead)
  user(@Param('id') id: string) {
    return this.admin.user(id);
  }

  @Patch('users/:id/role')
  @AdminEndpoint(Permission.RolesManage)
  role(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: ChangeRoleDto,
  ) {
    return this.admin.changeRole(actor, id, dto);
  }

  @Patch('users/:id')
  @AdminEndpoint(Permission.UsersManage)
  updateUser(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: UpdateAdminUserDto,
  ) {
    return this.admin.updateUser(actor, id, dto);
  }

  @Patch('users/:id/status')
  @AdminEndpoint(Permission.UsersManage)
  status(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: ChangeStatusDto,
  ) {
    return this.admin.changeStatus(actor, id, dto);
  }

  @Post('users/:id/revoke-sessions')
  @AdminEndpoint(Permission.UsersManage)
  revoke(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: AdminReasonDto,
  ) {
    return this.admin.revokeSessions(actor, id, dto);
  }

  @Get('audit-logs')
  @AdminEndpoint(Permission.AuditRead)
  audit(@Query() query: AuditQueryDto) {
    return this.admin.audit(query);
  }

  @Get('categories')
  @AdminEndpoint(Permission.CategoriesRead)
  categories(@Query() query: SystemCategoriesQueryDto) {
    return this.admin.categories(query);
  }

  @Get('exchange-rates')
  @AdminEndpoint(Permission.RatesManage)
  exchangeRates(@Query() query: AdminRatesQueryDto) {
    return this.admin.exchangeRates(query);
  }

  @Post('exchange-rates')
  @AdminEndpoint(Permission.RatesManage)
  upsertRate(@CurrentUser() actor: AuthUser, @Body() dto: UpsertAdminRateDto) {
    return this.rates.upsert(dto, actor, {
      reason: dto.reason,
      expectedUpdatedAt: dto.expectedUpdatedAt,
    });
  }

  @Post('categories')
  @AdminEndpoint(Permission.CategoriesManage)
  createCategory(
    @CurrentUser() actor: AuthUser,
    @Body() dto: CreateSystemCategoryDto,
  ) {
    return this.admin.createCategory(actor, dto);
  }

  @Patch('categories/:id')
  @AdminEndpoint(Permission.CategoriesManage)
  updateCategory(
    @CurrentUser() actor: AuthUser,
    @Param('id') id: string,
    @Body() dto: UpdateSystemCategoryDto,
  ) {
    return this.admin.updateCategory(actor, id, dto);
  }
}
