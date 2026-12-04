import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Prisma } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { SaveSearchDto } from './dto/saved-search.dto';
import { transactionQuery } from './transaction-query';

@Injectable()
export class SavedSearchesService {
  constructor(private readonly prisma: PrismaService) {}

  async list(userId: string) {
    return {
      success: true,
      data: await this.prisma.savedSearch.findMany({
        where: { userId },
        orderBy: [{ name: 'asc' }, { id: 'asc' }],
      }),
    };
  }

  async save(userId: string, dto: SaveSearchDto, id?: string) {
    transactionQuery(userId, dto.filters);
    const data = {
      name: dto.name,
      filters: JSON.parse(
        JSON.stringify(dto.filters),
      ) as Prisma.InputJsonObject,
    };
    try {
      const search = id
        ? await this.prisma.savedSearch.update({ where: { id, userId }, data })
        : await this.prisma.savedSearch.create({ data: { ...data, userId } });
      return { success: true, data: search };
    } catch (error) {
      if ((error as { code?: string }).code === 'P2002')
        throw new ConflictException('Tên tìm kiếm đã tồn tại');
      if ((error as { code?: string }).code === 'P2025')
        throw new NotFoundException('Tìm kiếm đã lưu không tồn tại');
      throw error;
    }
  }

  async remove(userId: string, id: string) {
    const result = await this.prisma.savedSearch.deleteMany({
      where: { id, userId },
    });
    if (!result.count)
      throw new NotFoundException('Tìm kiếm đã lưu không tồn tại');
    return { success: true };
  }
}
