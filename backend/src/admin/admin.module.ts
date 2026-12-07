import { Module } from '@nestjs/common';
import { AdminController } from './admin.controller';
import { AdminService } from './admin.service';
import { AdminMonitoringService } from './admin-monitoring.service';
import { RequestsModule } from '../requests/requests.module';

@Module({
  imports: [RequestsModule],
  controllers: [AdminController],
  providers: [AdminService, AdminMonitoringService],
})
export class AdminModule {}
