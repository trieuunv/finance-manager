import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Query,
  UseGuards,
} from '@nestjs/common';
import { TransactionsService } from './transactions.service';
import { CreateTransactionDto } from './dto/create-transaction.dto';
import { UpdateTransactionDto } from './dto/update-transaction.dto';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { CurrentUser } from '../common/decorators/current-user.decorator';

import { TransactionQueryDto } from './dto/transaction-query.dto';
import { SaveSearchDto } from './dto/saved-search.dto';
import { SavedSearchesService } from './saved-searches.service';

@Controller('transactions')
@UseGuards(JwtAuthGuard)
export class TransactionsController {
  constructor(
    private readonly transactionsService: TransactionsService,
    private readonly savedSearches: SavedSearchesService,
  ) {}

  @Get()
  async findAll(
    @CurrentUser('id') userId: string,
    @Query() query: TransactionQueryDto,
  ) {
    return this.transactionsService.findAll(userId, query);
  }

  @Get('saved-searches')
  listSavedSearches(@CurrentUser('id') userId: string) {
    return this.savedSearches.list(userId);
  }

  @Post('saved-searches')
  saveSearch(@CurrentUser('id') userId: string, @Body() dto: SaveSearchDto) {
    return this.savedSearches.save(userId, dto);
  }

  @Patch('saved-searches/:id')
  updateSearch(
    @CurrentUser('id') userId: string,
    @Param('id') id: string,
    @Body() dto: SaveSearchDto,
  ) {
    return this.savedSearches.save(userId, dto, id);
  }

  @Delete('saved-searches/:id')
  deleteSearch(@CurrentUser('id') userId: string, @Param('id') id: string) {
    return this.savedSearches.remove(userId, id);
  }

  @Get(':id')
  async findOne(@CurrentUser('id') userId: string, @Param('id') id: string) {
    return this.transactionsService.findOne(userId, id);
  }

  @Post()
  async create(
    @CurrentUser('id') userId: string,
    @Body() dto: CreateTransactionDto,
  ) {
    return this.transactionsService.create(userId, dto);
  }

  @Patch(':id')
  async update(
    @CurrentUser('id') userId: string,
    @Param('id') id: string,
    @Body() dto: UpdateTransactionDto,
  ) {
    return this.transactionsService.update(userId, id, dto);
  }

  @Delete(':id')
  async remove(@CurrentUser('id') userId: string, @Param('id') id: string) {
    return this.transactionsService.remove(userId, id);
  }
}
