import { ValidationPipe } from '@nestjs/common';
import { AdminService } from './admin.service';
import { AuditQueryDto } from './dto/admin.dto';

describe('Administrative audit history', () => {
  const pipe = new ValidationPipe({
    transform: true,
    whitelist: true,
    forbidNonWhitelisted: true,
  });
  const parse = (query: object) =>
    pipe.transform(query, {
      type: 'query',
      metatype: AuditQueryDto,
    }) as Promise<AuditQueryDto>;

  it('validates filters and trims opaque actor/target identifiers', async () => {
    await expect(
      parse({
        actorId: ' operator ',
        targetId: ' category ',
        action: 'SYSTEM_CATEGORY_UPDATED',
        actorRole: 'ADMIN',
        startDate: '2026-12-01',
        endDate: '2026-12-07',
        sort: 'oldest',
      }),
    ).resolves.toMatchObject({
      actorId: 'operator',
      targetId: 'category',
      page: 1,
      limit: 20,
      sort: 'oldest',
    });
    for (const query of [
      { action: 'UNKNOWN' },
      { actorRole: 'USER' },
      { sort: 'random' },
      { startDate: '2026-02-30' },
      { endDate: '2026-12-01T10:00:00Z' },
      { startDate: ['2026-12-01'] },
      { actorId: '  ' },
      { page: '0' },
      { limit: '101' },
      { reason: 'unbounded search' },
    ])
      await expect(parse(query)).rejects.toThrow();
  });

  it('combines filters, includes the entire UTC end day and orders ties deterministically', async () => {
    const prisma = {
      adminAuditLog: {
        findMany: jest.fn().mockResolvedValue([{ id: 'event' }]),
        count: jest.fn().mockResolvedValue(21),
      },
      $transaction: jest.fn((queries: Promise<unknown>[]) =>
        Promise.all(queries),
      ),
    };
    const query = await parse({
      actorId: 'operator',
      actorRole: 'ADMIN',
      action: 'SYSTEM_CATEGORY_UPDATED',
      targetType: 'CATEGORY',
      targetId: 'category',
      startDate: '2026-12-01',
      endDate: '2026-12-31',
      sort: 'oldest',
      page: '2',
    });
    const result = await new AdminService(prisma as never).audit(query);
    const where = {
      actorId: 'operator',
      actorRole: 'ADMIN',
      action: 'SYSTEM_CATEGORY_UPDATED',
      targetType: 'CATEGORY',
      targetId: 'category',
      createdAt: {
        gte: new Date('2026-12-01T00:00:00Z'),
        lt: new Date('2027-01-01T00:00:00Z'),
      },
    };
    expect(prisma.adminAuditLog.findMany).toHaveBeenCalledWith({
      where,
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
      skip: 20,
      take: 20,
    });
    expect(prisma.adminAuditLog.count).toHaveBeenCalledWith({ where });
    expect(prisma.$transaction).toHaveBeenCalledWith(expect.any(Array), {
      isolationLevel: 'RepeatableRead',
    });
    expect(result.meta).toMatchObject({ page: 2, total: 21, totalPages: 2 });
  });

  it('rejects reversed dates before accessing storage', async () => {
    const prisma = { $transaction: jest.fn() };
    await expect(
      new AdminService(prisma as never).audit(
        await parse({
          startDate: '2026-12-08',
          endDate: '2026-12-01',
        }),
      ),
    ).rejects.toThrow('Ngày bắt đầu');
    expect(prisma.$transaction).not.toHaveBeenCalled();
  });
});
