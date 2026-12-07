import { BadRequestException, NotFoundException } from '@nestjs/common';
import { TagsService } from './tags.service';

describe('TagsService', () => {
  let prisma: any;
  let service: TagsService;
  const tag = { id: 't1', userId: 'u1', name: 'Travel', color: '#2196F3', createdAt: new Date(), _count: { transactions: 3 } };

  beforeEach(() => {
    prisma = {
      tag: {
        findMany: jest.fn().mockResolvedValue([tag]),
        findFirst: jest.fn().mockResolvedValue(tag),
        create: jest.fn().mockResolvedValue(tag),
        update: jest.fn().mockResolvedValue(tag),
        delete: jest.fn().mockResolvedValue(tag),
      },
    };
    service = new TagsService(prisma);
  });

  it('lists only tags belonging to the current user with usage counts', async () => {
    const result = await service.findAll('u1');
    expect(prisma.tag.findMany.mock.calls[0][0].where).toEqual({ userId: 'u1' });
    expect(result.data[0].usageCount).toBe(3);
  });

  it('returns not found for another user tag', async () => {
    prisma.tag.findFirst.mockResolvedValue(null);
    await expect(service.findOne('u2', 't1')).rejects.toThrow(NotFoundException);
    expect(prisma.tag.findFirst).toHaveBeenCalledWith(expect.objectContaining({ where: { id: 't1', userId: 'u2' } }));
  });

  it('trims tag names and rejects blank values', async () => {
    prisma.tag.findFirst.mockResolvedValueOnce(null);
    await service.create('u1', { name: '  Travel  ' } as any);
    expect(prisma.tag.create.mock.calls[0][0].data.name).toBe('Travel');
    await expect(service.create('u1', { name: '   ' } as any)).rejects.toThrow(BadRequestException);
  });

  it('deletes only the tag row so transaction rows are retained', async () => {
    const result = await service.remove('u1', 't1');
    expect(prisma.tag.delete).toHaveBeenCalledWith({ where: { id: 't1' } });
    expect(result.success).toBe(true);
  });
});
