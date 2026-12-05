import { ValidationPipe } from '@nestjs/common';
import { AdminService } from './admin.service';
import { OperationsQueryDto, SystemCategoriesQueryDto } from './dto/admin.dto';

describe('Operational dashboard aggregation', () => {
  it('fills UTC dates with zeros and groups delivery states without exposing record details', async () => {
    const tx = {
      $queryRaw: jest
        .fn()
        .mockResolvedValueOnce([{ count: 2 }])
        .mockResolvedValueOnce([{ day: '2026-12-04', count: 3 }])
        .mockResolvedValueOnce([{ day: '2026-12-05', count: 4 }]),
      user: {
        count: jest.fn().mockResolvedValueOnce(5).mockResolvedValueOnce(1),
      },
      recurringTransaction: { count: jest.fn().mockResolvedValue(2) },
      notificationDelivery: {
        groupBy: jest.fn().mockResolvedValue([
          { status: 'PENDING', _count: { _all: 2 } },
          { status: 'SENT', _count: { _all: 3 } },
          { status: 'UNKNOWN', _count: { _all: 4 } },
          { status: 'EXPIRED', _count: { _all: 1 } },
        ]),
      },
    };
    const prisma = {
      $transaction: jest.fn((work: (value: typeof tx) => Promise<unknown>) =>
        work(tx),
      ),
    };
    const service = new AdminService(prisma as never);
    const result = await service.operations(
      7,
      new Date('2026-12-05T00:30:00Z'),
    );
    expect(result.data.series).toHaveLength(7);
    expect(result.data.series[0]).toEqual({
      day: '2026-11-29',
      newUsers: 0,
      adminActions: 0,
    });
    expect(result.data.series[5]).toEqual({
      day: '2026-12-04',
      newUsers: 3,
      adminActions: 0,
    });
    expect(result.data.summary).toMatchObject({
      validSessions: 2,
      newUsers: 3,
      adminActions: 4,
      recurringDue: 2,
    });
    expect(result.data.deliveries).toMatchObject({
      pending: 2,
      sent: 3,
      attention: 5,
      skipped: 0,
    });
  });

  const pipe = new ValidationPipe({
    transform: true,
    whitelist: true,
    forbidNonWhitelisted: true,
  });
  it('only accepts the supported dashboard periods and category filters', async () => {
    await expect(
      pipe.transform(
        { days: '30' },
        { type: 'query', metatype: OperationsQueryDto },
      ),
    ).resolves.toMatchObject({ days: 30 });
    for (const value of [
      { days: '0' },
      { days: '365' },
      { days: 'x' },
      { userId: 'someone' },
    ]) {
      await expect(
        pipe.transform(value, { type: 'query', metatype: OperationsQueryDto }),
      ).rejects.toThrow();
    }
    await expect(
      pipe.transform(
        { rootOnly: 'true', archived: 'false', search: ' Food ' },
        { type: 'query', metatype: SystemCategoriesQueryDto },
      ),
    ).resolves.toMatchObject({ search: 'Food' });
    for (const value of [
      { rootOnly: '1' },
      { archived: 'yes' },
      { type: 'TRANSFER' },
    ]) {
      await expect(
        pipe.transform(value, {
          type: 'query',
          metatype: SystemCategoriesQueryDto,
        }),
      ).rejects.toThrow();
    }
  });
});
