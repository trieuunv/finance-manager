import {
  Body,
  Controller,
  Delete,
  Get,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { CurrentUser } from '../common/decorators/current-user.decorator';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { DataService } from './data.service';
import { MonitoringService } from '../monitoring/monitoring.service';

@Controller('data')
@UseGuards(JwtAuthGuard)
export class DataController {
  constructor(
    private readonly data: DataService,
    private readonly monitoring: MonitoringService,
  ) {}

  @Get('transactions/export')
  exportTransactions(@CurrentUser('id') userId: string, @Query() query: any) {
    return this.data.exportTransactions(userId, query);
  }

  @Get('backup')
  backup(@CurrentUser('id') userId: string) {
    return this.data.backup(userId);
  }

  @Post('backup/import')
  restore(@CurrentUser('id') userId: string, @Body() body: any) {
    return this.monitoring.track('BACKUP_RESTORE', async (metrics) => {
      const result = await this.data.restore(userId, body);
      metrics.processed = 1;
      return result;
    });
  }

  @Post('transactions/import/preview')
  preview(@CurrentUser('id') userId: string, @Body() body: any) {
    return this.data.previewCsv(userId, body);
  }

  @Post('transactions/import')
  importCsv(@CurrentUser('id') userId: string, @Body() body: any) {
    return this.monitoring.track('CSV_IMPORT', async (metrics) => {
      const result = await this.data.importCsv(userId, body);
      metrics.processed = result.imported;
      metrics.skipped = result.duplicates;
      return result;
    });
  }

  @Delete('account')
  deleteAccount(@CurrentUser('id') userId: string, @Body() body: any) {
    return this.data.deleteAccount(userId, body);
  }
}
