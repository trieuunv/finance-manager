import { Module } from '@nestjs/common';
import { TransactionsService } from './transactions.service';
import { TransactionsController } from './transactions.controller';
import { SavedSearchesService } from './saved-searches.service';

@Module({
  controllers: [TransactionsController],
  providers: [TransactionsService, SavedSearchesService],
  exports: [TransactionsService],
})
export class TransactionsModule {}
