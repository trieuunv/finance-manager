import { NotificationsModule } from './notifications/notifications.module';
import { DataModule } from './data/data.module';
import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { ScheduleModule } from '@nestjs/schedule';
import { AppController } from './app.controller';
import { AppService } from './app.service';
import { PrismaModule } from './prisma/prisma.module';
import { AuthModule } from './auth/auth.module';
import { WalletsModule } from './wallets/wallets.module';
import { CategoriesModule } from './categories/categories.module';
import { TransactionsModule } from './transactions/transactions.module';
import { BudgetsModule } from './budgets/budgets.module';
import { ReportsModule } from './reports/reports.module';
import { SavingsGoalsModule } from './savings-goals/savings-goals.module';
import { DebtsLoansModule } from './debts-loans/debts-loans.module';
import { TagsModule } from './tags/tags.module';
import { RecurringTransactionsModule } from './recurring-transactions/recurring-transactions.module';
import { OcrModule } from './ocr/ocr.module';
import { ExchangeRatesModule } from './exchange-rates/exchange-rates.module';
import { SplitBillsModule } from './split-bills/split-bills.module';
import { GroupsModule } from './groups/groups.module';
import { AdminModule } from './admin/admin.module';
import { RequestsModule } from './requests/requests.module';
import { MonitoringModule } from './monitoring/monitoring.module';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),
    ScheduleModule.forRoot(),
    PrismaModule,
    MonitoringModule,
    ExchangeRatesModule,
    AuthModule,
    AdminModule,
    RequestsModule,
    WalletsModule,
    CategoriesModule,
    TransactionsModule,
    BudgetsModule,
    ReportsModule,
    SavingsGoalsModule,
    DebtsLoansModule,
    TagsModule,
    RecurringTransactionsModule,
    OcrModule,
    SplitBillsModule,
    GroupsModule,
    NotificationsModule,
    DataModule,
  ],
  controllers: [AppController],
  providers: [AppService],
})
export class AppModule {}
