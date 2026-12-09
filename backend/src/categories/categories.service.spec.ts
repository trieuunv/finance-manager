import { BadRequestException } from '@nestjs/common';
import { TransactionType } from '@prisma/client';
import { CategoriesService } from './categories.service';

describe('CategoriesService hierarchy and lifecycle', () => {
  let prisma: any;
  let service: CategoriesService;

  beforeEach(() => {
    prisma = {
      category: {
        count: jest.fn(),
        create: jest.fn(),
        createMany: jest.fn(),
        findFirst: jest.fn(),
        findMany: jest.fn(),
        update: jest.fn(),
        updateMany: jest.fn(),
        delete: jest.fn(),
      },
      transaction: { count: jest.fn() },
      budget: { count: jest.fn() },
      recurringTransaction: { count: jest.fn() },
      $transaction: jest.fn(),
    };
    service = new CategoriesService(prisma);
  });

  it('takes a database advisory lock before checking default seeding', async () => {
    const executeRaw = jest.fn().mockResolvedValue(0);
    const tx = { $executeRaw: executeRaw, category: { count: jest.fn().mockResolvedValue(1) } };
    prisma.$transaction.mockImplementation((callback) => callback(tx));

    await service.seedDefaultCategories('owner-1');

    expect(executeRaw).toHaveBeenCalledTimes(1);
    expect(tx.category.count).toHaveBeenCalledWith({ where: { userId: 'owner-1' } });
  });

  it('rejects a category parent owned by another user', async () => {
    prisma.category.findFirst.mockResolvedValue(null);

    await expect(
      service.create('owner-1', {
        name: 'Subcategory',
        parentId: 'foreign-parent',
        type: TransactionType.EXPENSE,
      }),
    ).rejects.toThrow('Danh mục cha không tồn tại');
  });

  it('requires a child to share the parent transaction type', async () => {
    prisma.category.findFirst.mockResolvedValue({
      id: 'parent',
      parentId: null,
      type: TransactionType.EXPENSE,
    });

    await expect(
      service.create('owner-1', {
        name: 'Salary bonus',
        parentId: 'parent',
        type: TransactionType.INCOME,
      }),
    ).rejects.toThrow('Danh mục con phải cùng loại thu/chi với danh mục cha');
  });

  it('rejects archiving a parent while it has active children', async () => {
    prisma.category.findFirst.mockResolvedValue({ id: 'parent', userId: 'owner-1', isArchived: false, parentId: null, type: TransactionType.EXPENSE });
    prisma.category.count.mockResolvedValue(1);

    await expect(
      service.update('owner-1', 'parent', { isArchived: true }),
    ).rejects.toThrow(BadRequestException);
  });

  it('prevents changing the type of a category already used by financial data', async () => {
    prisma.category.findFirst.mockResolvedValue({ id: 'category', userId: 'owner-1', isArchived: false, parentId: null, type: TransactionType.EXPENSE });
    prisma.category.findMany.mockResolvedValue([]);
    prisma.transaction.count.mockResolvedValue(1);
    prisma.budget.count.mockResolvedValue(0);
    prisma.recurringTransaction.count.mockResolvedValue(0);

    await expect(
      service.update('owner-1', 'category', { type: TransactionType.INCOME }),
    ).rejects.toThrow('Không thể đổi loại danh mục đã được sử dụng');
  });
});
