import { BadRequestException, NotFoundException } from '@nestjs/common';
import { validateOwnedTagIds } from './tag-ownership';

describe('validateOwnedTagIds', () => {
  it('accepts an empty list so callers can remove all tags', async () => {
    const prisma = { tag: { findMany: jest.fn() } };
    await expect(validateOwnedTagIds(prisma as any, 'u1', [])).resolves.toBeUndefined();
    expect(prisma.tag.findMany).not.toHaveBeenCalled();
  });

  it('rejects duplicate IDs before querying the database', async () => {
    const prisma = { tag: { findMany: jest.fn() } };
    await expect(validateOwnedTagIds(prisma as any, 'u1', ['t1', 't1']))
      .rejects.toThrow(BadRequestException);
    expect(prisma.tag.findMany).not.toHaveBeenCalled();
  });

  it('rejects a tag that is missing or owned by another user', async () => {
    const prisma = { tag: { findMany: jest.fn().mockResolvedValue([]) } };
    await expect(validateOwnedTagIds(prisma as any, 'u1', ['foreign']))
      .rejects.toThrow(NotFoundException);
    expect(prisma.tag.findMany).toHaveBeenCalledWith({
      where: { userId: 'u1', id: { in: ['foreign'] } },
      select: { id: true },
    });
  });

  it('accepts owned IDs', async () => {
    const prisma = { tag: { findMany: jest.fn().mockResolvedValue([{ id: 't1' }, { id: 't2' }]) } };
    await expect(validateOwnedTagIds(prisma as any, 'u1', ['t1', 't2']))
      .resolves.toBeUndefined();
  });
});
