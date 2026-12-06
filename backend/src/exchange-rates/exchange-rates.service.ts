import {
  BadRequestException,
  ConflictException,
  Injectable,
} from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { UpsertExchangeRateDto } from './dto/upsert-exchange-rate.dto';
import { AuthUser } from '../common/decorators/current-user.decorator';
import {
  adminTransaction,
  auditAdmin,
} from '../common/security/admin-transaction';
import { Permission } from '../common/security/permissions';
import { roundCurrency } from '../common/utils/currencies';

export interface RateLookup {
  /** Latest rate for each "from->to" pair on or before the requested date. */
  find(from: string, to: string): number | null;
}

/** Pure conversion: direct rate, then inverse rate. Returns null when unknown. */
export function convertAmount(
  amount: number,
  from: string,
  to: string,
  rates: RateLookup,
): number | null {
  if (from === to) return amount;
  const direct = rates.find(from, to);
  if (direct !== null && direct > 0) return amount * direct;
  const inverse = rates.find(to, from);
  if (inverse !== null && inverse > 0) return amount / inverse;
  if (from !== 'VND' && to !== 'VND') {
    const fromToVnd = rates.find(from, 'VND');
    const vndToFrom = rates.find('VND', from);
    const toToVnd = rates.find(to, 'VND');
    const vndToTo = rates.find('VND', to);
    const sourceRate = fromToVnd ?? (vndToFrom && vndToFrom > 0 ? 1 / vndToFrom : null);
    const targetRate = toToVnd ?? (vndToTo && vndToTo > 0 ? 1 / vndToTo : null);
    if (sourceRate !== null && targetRate !== null && targetRate > 0) {
      return amount * sourceRate / targetRate;
    }
  }
  return null;
}

const toDay = (d: Date) =>
  new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));

@Injectable()
export class ExchangeRatesService {
  constructor(private readonly prisma: PrismaService) {}

  async upsert(
    dto: UpsertExchangeRateDto,
    actor: AuthUser,
    options: { reason?: string; expectedUpdatedAt?: string } = {},
  ) {
    const fromCurrency = dto.fromCurrency.toUpperCase();
    const toCurrency = (dto.toCurrency || 'VND').toUpperCase();
    if (fromCurrency === toCurrency) {
      throw new BadRequestException('Hai loại tiền tệ phải khác nhau');
    }
    const effectiveDate = toDay(
      dto.effectiveDate ? new Date(dto.effectiveDate) : new Date(),
    );

    return adminTransaction(
      this.prisma,
      actor,
      Permission.RatesManage,
      async (tx) => {
        const key = { fromCurrency, toCurrency, effectiveDate };
        const before = await tx.exchangeRate.findUnique({
          where: { fromCurrency_toCurrency_effectiveDate: key },
        });
        if (
          options.expectedUpdatedAt &&
          (!before ||
            before.updatedAt.getTime() !==
              new Date(options.expectedUpdatedAt).getTime())
        ) {
          throw new ConflictException(
            'Tỷ giá đã thay đổi. Vui lòng tải lại dữ liệu.',
          );
        }
        const row = await tx.exchangeRate.upsert({
          where: {
            fromCurrency_toCurrency_effectiveDate: {
              fromCurrency,
              toCurrency,
              effectiveDate,
            },
          },
          create: { fromCurrency, toCurrency, rate: dto.rate, effectiveDate },
          update: { rate: dto.rate },
        });

        await auditAdmin(
          tx,
          actor,
          'EXCHANGE_RATE_UPDATED',
          'EXCHANGE_RATE',
          row.id,
          options.reason ?? 'Update global exchange rate',
          before ? { rate: Number(before.rate) } : undefined,
          {
            fromCurrency,
            toCurrency,
            effectiveDate: effectiveDate.toISOString(),
            rate: Number(row.rate),
          },
        );
        return { success: true, data: { ...row, rate: Number(row.rate) } };
      },
    );
  }

  async list(from?: string, to?: string) {
    const rows = await this.prisma.exchangeRate.findMany({
      where: {
        fromCurrency: from?.toUpperCase(),
        toCurrency: to?.toUpperCase(),
      },
      orderBy: { effectiveDate: 'desc' },
      take: 200,
    });
    return {
      success: true,
      data: rows.map((r) => ({ ...r, rate: Number(r.rate) })),
    };
  }

  /** Loads latest rates (on or before `date`) for the given currencies into a lookup. */
  async loadLookup(
    currencies: string[],
    date: Date = new Date(),
  ): Promise<RateLookup> {
    const list = [...new Set([...currencies, 'VND'].map((c) => c.toUpperCase()))];
    const rows = list.length
      ? await this.prisma.exchangeRate.findMany({
          where: {
            effectiveDate: { lte: date },
            OR: [{ fromCurrency: { in: list } }, { toCurrency: { in: list } }],
          },
          orderBy: { effectiveDate: 'desc' },
        })
      : [];

    const map = new Map<string, number>();
    for (const r of rows) {
      const key = `${r.fromCurrency}->${r.toCurrency}`;
      if (!map.has(key)) map.set(key, Number(r.rate)); // rows are newest-first
    }
    return {
      find: (f, t) => map.get(`${f.toUpperCase()}->${t.toUpperCase()}`) ?? null,
    };
  }

  async convert(amount: number, from: string, to: string, date?: Date) {
    const quote = await this.quote(amount, from, to, date);
    return quote?.result ?? null;
  }

  async quote(amount: number, from: string, to: string, date = new Date()) {
    const source = from.toUpperCase();
    const target = to.toUpperCase();
    if (source === target) {
      return { result: roundCurrency(amount, target), rate: 1, effectiveDate: toDay(date) };
    }

    const currencies = [...new Set([source, target, 'VND'])];
    const rows = await this.prisma.exchangeRate.findMany({
      where: {
        effectiveDate: { lte: date },
        OR: [{ fromCurrency: { in: currencies } }, { toCurrency: { in: currencies } }],
      },
      orderBy: { effectiveDate: 'desc' },
    });
    const findRate = (a: string, b: string) => {
      const direct = rows.find((row) => row.fromCurrency === a && row.toCurrency === b);
      if (direct) return { rate: Number(direct.rate), date: direct.effectiveDate };
      const inverse = rows.find((row) => row.fromCurrency === b && row.toCurrency === a);
      return inverse && Number(inverse.rate) > 0
        ? { rate: 1 / Number(inverse.rate), date: inverse.effectiveDate }
        : null;
    };

    let conversion = findRate(source, target);
    if (!conversion) {
      const sourceToVnd = findRate(source, 'VND');
      const targetToVnd = findRate(target, 'VND');
      if (sourceToVnd && targetToVnd && targetToVnd.rate > 0) {
        conversion = {
          rate: sourceToVnd.rate / targetToVnd.rate,
          date: sourceToVnd.date < targetToVnd.date ? sourceToVnd.date : targetToVnd.date,
        };
      }
    }
    if (!conversion || !Number.isFinite(conversion.rate) || conversion.rate <= 0) return null;

    return {
      result: roundCurrency(amount * conversion.rate, target),
      rate: conversion.rate,
      effectiveDate: conversion.date,
    };
  }
}
