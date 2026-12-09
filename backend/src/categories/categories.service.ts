import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { CreateCategoryDto } from './dto/create-category.dto';
import { UpdateCategoryDto } from './dto/update-category.dto';
import { TransactionType } from '@prisma/client';
import { suggestCategories } from './category-suggestion';

const DEFAULT_CATEGORIES = [
  // EXPENSES
  {
    name: 'Ăn uống',
    icon: 'restaurant',
    color: '#EF4444',
    type: TransactionType.EXPENSE,
    subs: [
      { name: 'Ăn trưa', icon: 'lunch_dining', color: '#F87171' },
      { name: 'Cà phê & Bánh', icon: 'local_cafe', color: '#FCA5A5' },
      { name: 'Đi chợ & Siêu thị', icon: 'shopping_cart', color: '#FECACA' },
    ],
  },
  {
    name: 'Di chuyển',
    icon: 'directions_car',
    color: '#F59E0B',
    type: TransactionType.EXPENSE,
    subs: [
      { name: 'Xăng xe', icon: 'local_gas_station', color: '#FBBF24' },
      { name: 'Bảo dưỡng xe', icon: 'build', color: '#FDE047' },
      { name: 'Taxi / Grab', icon: 'local_taxi', color: '#FEF08A' },
    ],
  },
  {
    name: 'Hóa đơn & Tiện ích',
    icon: 'receipt_long',
    color: '#3B82F6',
    type: TransactionType.EXPENSE,
    subs: [
      { name: 'Tiền điện', icon: 'bolt', color: '#60A5FA' },
      { name: 'Tiền nước', icon: 'water_drop', color: '#93C5FD' },
      { name: 'Tiền Internet', icon: 'wifi', color: '#BFDBFE' },
    ],
  },
  {
    name: 'Mua sắm & Giải trí',
    icon: 'shopping_bag',
    color: '#EC4899',
    type: TransactionType.EXPENSE,
    subs: [
      { name: 'Quần áo', icon: 'checkroom', color: '#F472B6' },
      { name: 'Xem phim & Chơi game', icon: 'sports_esports', color: '#FBCFE8' },
    ],
  },
  {
    name: 'Sức khỏe & Y tế',
    icon: 'medical_services',
    color: '#10B981',
    type: TransactionType.EXPENSE,
    subs: [
      { name: 'Thuốc & Khám bệnh', icon: 'medication', color: '#34D399' },
    ],
  },
  // INCOMES
  {
    name: 'Lương',
    icon: 'payments',
    color: '#10B981',
    type: TransactionType.INCOME,
    subs: [],
  },
  {
    name: 'Thưởng & Phụ cấp',
    icon: 'card_giftcard',
    color: '#06B6D4',
    type: TransactionType.INCOME,
    subs: [],
  },
  {
    name: 'Đầu tư & Thu nhập khác',
    icon: 'trending_up',
    color: '#8B5CF6',
    type: TransactionType.INCOME,
    subs: [],
  },
];

@Injectable()
export class CategoriesService {
  constructor(private readonly prisma: PrismaService) {}

  async seedDefaultCategories(userId: string) {
    await this.prisma.$transaction(async (tx) => {
      await tx.$executeRaw`SELECT pg_advisory_xact_lock(hashtext(${userId}), hashtext('default_categories'))`;
      const existingCount = await tx.category.count({ where: { userId } });
      if (existingCount > 0) return;

      for (const cat of DEFAULT_CATEGORIES) {
        const parent = await tx.category.create({
          data: { userId, name: cat.name, icon: cat.icon, color: cat.color, type: cat.type },
        });
        if (cat.subs.length) {
          await tx.category.createMany({
            data: cat.subs.map((sub) => ({
              userId,
              name: sub.name,
              icon: sub.icon,
              color: sub.color,
              type: cat.type,
              parentId: parent.id,
            })),
          });
        }
      }
    });
  }

  async findAll(userId: string, includeArchived = false) {
    await this.seedDefaultCategories(userId);

    const categories = await this.prisma.category.findMany({
      where: {
        OR: [{ userId }, { userId: null }],
        parentId: null,
        isArchived: includeArchived ? undefined : false,
      },
      include: {
        children: { where: { isArchived: includeArchived ? undefined : false }, orderBy: { name: 'asc' } },
      },
      orderBy: { name: 'asc' },
    });

    const serialized = categories.map((cat) => ({
      ...cat,
      isDefault: cat.userId === null,
      subCategories: cat.children.filter((sub) => sub.userId === cat.userId).map((sub) => ({
        ...sub,
        isDefault: sub.userId === null,
        subCategories: [],
      })),
    }));

    return {
      success: true,
      data: serialized,
    };
  }

  async create(userId: string, dto: CreateCategoryDto) {
    const type = dto.type || TransactionType.EXPENSE;
    if (dto.parentId) {
      const parent = await this.prisma.category.findFirst({
        where: { id: dto.parentId, userId, isArchived: false },
      });
      if (!parent) {
        throw new NotFoundException('Danh mục cha không tồn tại');
      }
      if (parent.parentId) throw new BadRequestException('Danh mục con không thể có danh mục con khác');
      if (parent.type !== type) throw new BadRequestException('Danh mục con phải cùng loại thu/chi với danh mục cha');
    }

    const category = await this.prisma.category.create({
      data: {
        userId,
        name: dto.name,
        icon: dto.icon || 'category',
        color: dto.color || '#38BDF8',
        type,
        parentId: dto.parentId || null,
      },
      include: {
        children: true,
      },
    });

    return {
      success: true,
      data: {
        ...category,
        isDefault: false,
        subCategories: [],
      },
    };
  }

  async update(userId: string, id: string, dto: UpdateCategoryDto) {
    const existing = await this.prisma.category.findFirst({ where: { id, userId } });
    if (!existing) throw new NotFoundException('Danh mục không tồn tại');

    const nextType = dto.type ?? existing.type;
    const nextParentId = dto.parentId === undefined ? existing.parentId : dto.parentId;
    if (dto.type && dto.type !== existing.type) {
      const childIds = (await this.prisma.category.findMany({ where: { parentId: id }, select: { id: true } })).map((item) => item.id);
      const ids = [id, ...childIds];
      const [transactions, budgets, recurring] = await Promise.all([
        this.prisma.transaction.count({ where: { categoryId: { in: ids } } }),
        this.prisma.budget.count({ where: { categoryId: { in: ids } } }),
        this.prisma.recurringTransaction.count({ where: { categoryId: { in: ids } } }),
      ]);
      if (transactions || budgets || recurring) {
        throw new BadRequestException('Không thể đổi loại danh mục đã được sử dụng; hãy tạo danh mục mới');
      }
    }
    if (nextParentId) {
      if (nextParentId === id) throw new BadRequestException('Danh mục không thể là cha của chính nó');
      const parent = await this.prisma.category.findFirst({ where: { id: nextParentId, userId, isArchived: false } });
      if (!parent) throw new NotFoundException('Danh mục cha không tồn tại');
      if (parent.parentId) throw new BadRequestException('Chỉ hỗ trợ tối đa hai cấp danh mục');
      if (parent.type !== nextType) throw new BadRequestException('Danh mục con phải cùng loại thu/chi với danh mục cha');
    }

    const isArchived = dto.isArchived ?? existing.isArchived;
    if (isArchived && !existing.isArchived) {
      const children = await this.prisma.category.count({ where: { parentId: id, isArchived: false } });
      if (children) throw new BadRequestException('Hãy lưu trữ danh mục con trước khi lưu trữ danh mục cha');
    }
    if (!isArchived && existing.isArchived && existing.parentId) {
      const parent = await this.prisma.category.findFirst({ where: { id: existing.parentId, userId, isArchived: false } });
      if (!parent) throw new BadRequestException('Hãy khôi phục danh mục cha trước');
    }

    const result = await this.prisma.$transaction(async (tx) => {
      const updated = await tx.category.update({
        where: { id },
        data: {
          name: dto.name?.trim(),
          icon: dto.icon,
          color: dto.color,
          type: dto.type,
          parentId: dto.parentId,
          isArchived: dto.isArchived,
        },
        include: { children: true },
      });
      if (dto.type && dto.type !== existing.type && !existing.parentId) {
        await tx.category.updateMany({ where: { parentId: id }, data: { type: dto.type } });
      }
      return updated;
    });
    return { success: true, data: { ...result, isDefault: false, subCategories: result.children.map((child) => ({ ...child, isDefault: false, subCategories: [] })) } };
  }

  async remove(userId: string, id: string) {
    const category = await this.prisma.category.findFirst({
      where: { id, userId },
      include: { children: true },
    });

    if (!category) {
      throw new NotFoundException('Danh mục không tồn tại');
    }

    if (category.children && category.children.length > 0) {
      throw new BadRequestException('Không thể xóa danh mục cha khi vẫn còn danh mục con');
    }

    const [transactions, budgets, recurring] = await Promise.all([
      this.prisma.transaction.count({ where: { categoryId: id } }),
      this.prisma.budget.count({ where: { categoryId: id } }),
      this.prisma.recurringTransaction.count({ where: { categoryId: id } }),
    ]);
    if (transactions || budgets || recurring) {
      throw new BadRequestException('Danh mục đã được sử dụng; hãy lưu trữ để giữ lại lịch sử');
    }

    await this.prisma.category.delete({
      where: { id },
    });

    return { success: true, message: 'Đã xóa danh mục thành công' };
  }

  async suggest(userId: string, note: string, type?: string) {
    const history = await this.prisma.transaction.findMany({
      where: {
        userId,
        categoryId: { not: null },
        note: { not: '' },
        type: type ? (type as TransactionType) : undefined,
      },
      select: { note: true, categoryId: true },
      orderBy: { transactionDate: 'desc' },
      take: 1000,
    });

    const suggestions = suggestCategories(
      note,
      history.map((h) => ({ note: h.note ?? '', categoryId: h.categoryId as string })),
    );

    const categories = await this.prisma.category.findMany({
      where: { id: { in: suggestions.map((s) => s.categoryId) } },
      select: { id: true, name: true, icon: true, color: true },
    });

    return {
      success: true,
      data: suggestions.flatMap((s) => {
        const category = categories.find((c) => c.id === s.categoryId);
        return category ? [{ ...s, category }] : [];
      }),
    };
  }
}
