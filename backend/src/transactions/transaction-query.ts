import { BadRequestException } from '@nestjs/common';
import { Prisma, TransactionType } from '@prisma/client';
import { TransactionFiltersDto } from './dto/transaction-query.dto';

// A date-only upper bound includes the whole UTC calendar day. Timestamp bounds
// retain their exact instant, so clients can send local day boundaries in UTC.
export function transactionQuery(userId: string, query: TransactionFiltersDto) {
  const where: Prisma.TransactionWhereInput = { userId };
  if (query.walletId) where.walletId = query.walletId;
  if (query.categoryId) where.categoryId = query.categoryId;
  if (query.type) where.type = query.type as TransactionType;
  if (query.currency) where.wallet = { currency: query.currency };
  if (query.tagIds?.length) {
    where.tags = { some: { tagId: { in: query.tagIds } } };
  }
  const start = query.startDate ? new Date(query.startDate) : undefined;
  const end = query.endDate ? new Date(query.endDate) : undefined;
  const dayOnly = query.endDate?.match(/^\d{4}-\d{2}-\d{2}$/);
  const upper = end && dayOnly ? new Date(end.getTime() + 86400000) : end;
  if (
    (start && !Number.isFinite(start.getTime())) ||
    (end && !Number.isFinite(end.getTime()))
  ) {
    throw new BadRequestException('Khoảng ngày không hợp lệ');
  }
  if (start && upper && (dayOnly ? start >= upper : start > upper))
    throw new BadRequestException('Ngày bắt đầu phải trước ngày kết thúc');
  if (start || end) {
    where.transactionDate = {
      ...(start ? { gte: start } : {}),
      ...(end ? (dayOnly ? { lt: upper } : { lte: end }) : {}),
    };
  }
  if (
    query.minAmount != null &&
    query.maxAmount != null &&
    query.minAmount > query.maxAmount
  ) {
    throw new BadRequestException(
      'Số tiền tối thiểu phải nhỏ hơn hoặc bằng số tiền tối đa',
    );
  }
  if (query.minAmount != null || query.maxAmount != null) {
    where.amount = {
      ...(query.minAmount != null ? { gte: query.minAmount } : {}),
      ...(query.maxAmount != null ? { lte: query.maxAmount } : {}),
    };
  }
  if (query.search)
    where.note = { contains: query.search, mode: 'insensitive' };
  const sortBy = query.sortBy ?? 'transactionDate';
  const orderBy: Prisma.TransactionOrderByWithRelationInput[] = [
    { [sortBy]: query.sortOrder ?? 'desc' },
    ...(sortBy === 'amount' ? [{ transactionDate: 'desc' as const }] : []),
    { id: 'desc' },
  ];
  return { where, orderBy };
}
