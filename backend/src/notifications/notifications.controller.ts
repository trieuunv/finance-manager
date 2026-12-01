import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Patch, Post, Put, Query, UseGuards } from '@nestjs/common';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import { NotificationsService } from './notifications.service';
import { PushService } from './push.service';
import { CreateReminderDto, DisplayNotificationDto, LocalCoverageDto, NotificationDeviceDto, NotificationSettingsDto, OpenNotificationDto, UpdateReminderDto } from './dto/notification.dto';

@Controller('notifications')
@UseGuards(JwtAuthGuard)
export class NotificationsController {
  constructor(private service: NotificationsService, private push: PushService) {}
  @Get('settings') settings(@CurrentUser('id') id: string) { return this.service.getSettings(id); }
  @Put('settings') updateSettings(@CurrentUser('id') id: string, @Body() dto: NotificationSettingsDto) { return this.service.updateSettings(id, dto); }
  @Get('capabilities') capabilities() { return { pushConfigured: this.push.configured, localPlanLimit: 48, horizonDays: 30 }; }
  @Get('reminders') reminders(@CurrentUser('id') id: string) { return this.service.reminders(id); }
  @Post('reminders') createReminder(@CurrentUser('id') id: string, @Body() dto: CreateReminderDto) { return this.service.createReminder(id, dto); }
  @Patch('reminders/:id') updateReminder(@CurrentUser('id') userId: string, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateReminderDto) { return this.service.updateReminder(userId, id, dto); }
  @Delete('reminders/:id') removeReminder(@CurrentUser('id') userId: string, @Param('id', ParseUUIDPipe) id: string) { return this.service.removeReminder(userId, id); }
  @Get('plan') plan(@CurrentUser('id') id: string) { return this.service.getPlan(id); }
  @Get('inbox') inbox(@CurrentUser('id') id: string, @Query('cursor', new ParseUUIDPipe({ optional: true })) cursor?: string) { return this.service.inbox(id, cursor); }
  @Post('read-all') @HttpCode(200) readAll(@CurrentUser('id') id: string) { return this.service.readAll(id); }
  @Post('claim-display') @HttpCode(200) display(@CurrentUser('id') id: string, @CurrentUser('sessionId') sid: string, @Body() dto: DisplayNotificationDto) { return this.service.claimDisplay(id, sid, dto.installationId, dto.eventKey); }
  @Post('open') @HttpCode(200) open(@CurrentUser('id') id: string, @Body() dto: OpenNotificationDto) { return this.service.open(id, dto.eventKey); }
  @Put('device') device(@CurrentUser('id') id: string, @CurrentUser('sessionId') sid: string, @Body() dto: NotificationDeviceDto) { return this.service.registerDevice(id, sid, dto); }
  @Delete('device/:id') disableDevice(@CurrentUser('id') userId: string, @Param('id', ParseUUIDPipe) id: string) { return this.service.disableDevice(userId, id); }
  @Put('local-coverage') coverage(@CurrentUser('id') id: string, @CurrentUser('sessionId') sid: string, @Body() dto: LocalCoverageDto) { return this.service.acknowledgeCoverage(id, sid, dto); }
}
