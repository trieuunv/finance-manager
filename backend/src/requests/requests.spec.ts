import { ValidationPipe } from '@nestjs/common';
import {
  CreateRequestDto,
  RequestsQueryDto,
  UpdateRequestDto,
} from './dto/request.dto';
import { Permission, permissionsFor } from '../common/security/permissions';

describe('Request contracts', () => {
  const pipe = new ValidationPipe({
    transform: true,
    whitelist: true,
    forbidNonWhitelisted: true,
  });
  it('trims content, enforces limits and refuses client-controlled ownership/status', async () => {
    const body = {
      clientRequestId: '3c621272-41ab-4d16-842b-d8460f00c123',
      type: 'SUPPORT',
      subject: '  Help please  ',
      description: '  Description of the issue  ',
    };
    await expect(
      pipe.transform(body, { type: 'body', metatype: CreateRequestDto }),
    ).resolves.toMatchObject({
      subject: 'Help please',
      description: 'Description of the issue',
    });
    for (const extra of [
      { userId: 'forged' },
      { status: 'RESOLVED' },
      { assignedToId: 'forged' },
      { description: '   ' },
      { type: 'INVALID' },
    ]) {
      await expect(
        pipe.transform(
          { ...body, ...extra },
          { type: 'body', metatype: CreateRequestDto },
        ),
      ).rejects.toThrow();
    }
  });
  it('requires an integer version and rejects null mutation fields', async () => {
    const body = {
      status: 'IN_PROGRESS',
      expectedVersion: 1,
      reason: 'Triage request',
    };
    await expect(
      pipe.transform(body, { type: 'body', metatype: UpdateRequestDto }),
    ).resolves.toMatchObject(body);
    for (const extra of [
      { expectedVersion: undefined },
      { expectedVersion: 0 },
      { expectedVersion: '1' },
      { response: null },
      { response: ' ' },
      { takeOwnership: null },
      { takeOwnership: 'true' },
    ]) {
      await expect(
        pipe.transform(
          { ...body, ...extra },
          { type: 'body', metatype: UpdateRequestDto },
        ),
      ).rejects.toThrow();
    }
  });
  it('paginates and validates filters with both administrative roles authorized', async () => {
    await expect(
      pipe.transform(
        { page: '2', type: 'DATA_EXPORT', assignment: 'mine' },
        { type: 'query', metatype: RequestsQueryDto },
      ),
    ).resolves.toMatchObject({ page: 2, limit: 20 });
    for (const role of ['ADMIN', 'SUPER_ADMIN'] as const) {
      expect(permissionsFor(role)).toContain(Permission.RequestsRead);
      expect(permissionsFor(role)).toContain(Permission.RequestsManage);
    }
    expect(permissionsFor('USER')).not.toContain(Permission.RequestsManage);
    for (const query of [
      { status: 'INVALID' },
      { assignment: 'someone' },
      { page: 0 },
      { limit: 101 },
    ])
      await expect(
        pipe.transform(query, { type: 'query', metatype: RequestsQueryDto }),
      ).rejects.toThrow();
  });
});
