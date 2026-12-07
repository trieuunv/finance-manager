import { BadRequestException, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';

/** Reject duplicate or foreign tag IDs before a transaction is changed. */
export async function validateOwnedTagIds(
  prisma: PrismaService,
  userId: string,
  tagIds?: string[],
) {
  if (tagIds === undefined) return;
  if (new Set(tagIds).size !== tagIds.length) {
    throw new BadRequestException('Không được chọn nhãn trùng lặp');
  }
  if (tagIds.length === 0) return;

  const tags = await prisma.tag.findMany({
    where: { userId, id: { in: tagIds } },
    select: { id: true },
  });
  if (tags.length !== tagIds.length) {
    throw new NotFoundException('Một hoặc nhiều nhãn không tồn tại hoặc không thuộc về bạn');
  }
}
