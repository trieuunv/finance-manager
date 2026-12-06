import { BadRequestException } from '@nestjs/common';
import { MonitoringService } from './monitoring.service';

describe('MonitoringService', () => {
  const create = jest.fn(),
    update = jest.fn(),
    deleteMany = jest.fn();
  const service = new MonitoringService({
    operationalRun: { create, update, deleteMany },
  } as never);
  beforeEach(() => {
    jest.clearAllMocks();
    create.mockResolvedValue({ id: 'run' });
    update.mockResolvedValue({});
  });

  it('records successful operations and treats duplicate CSV rows as normal skips', async () => {
    const result = await service.track('CSV_IMPORT', async (metrics) => {
      metrics.processed = 2;
      metrics.skipped = 1;
      return 'saved';
    });
    expect(result).toBe('saved');
    expect(update).toHaveBeenCalledWith(
      expect.objectContaining({
        data: expect.objectContaining({
          status: 'SUCCEEDED',
          processed: 2,
          skipped: 1,
        }),
      }),
    );
  });

  it('keeps error messages and request contents out of stored metadata', async () => {
    const error = new BadRequestException('secret financial data');
    await expect(
      service.track('BACKUP_RESTORE', async () => {
        throw error;
      }),
    ).rejects.toBe(error);
    expect(update.mock.calls[0][0].data).toMatchObject({
      status: 'FAILED',
      errorCode: 'REQUEST_REJECTED',
      failed: 1,
    });
    expect(JSON.stringify(update.mock.calls)).not.toContain('secret');
  });

  it('does not change operation outcomes when monitoring storage fails', async () => {
    create.mockRejectedValueOnce(new Error('offline'));
    await expect(service.track('CSV_IMPORT', async () => 42)).resolves.toBe(42);
    update.mockRejectedValueOnce(new Error('offline'));
    await expect(service.track('CSV_IMPORT', async () => 43)).resolves.toBe(43);
    const error = new Error('operation failed');
    update.mockRejectedValueOnce(new Error('offline'));
    await expect(
      service.track('CSV_IMPORT', async () => {
        throw error;
      }),
    ).rejects.toBe(error);
  });

  it('marks mixed outcomes as partial and expires only records older than 30 days', async () => {
    await service.finish('run', {
      processed: 2,
      skipped: 0,
      failed: 1,
      errorCode: 'NOTIFICATION_SYNC_FAILED',
    });
    expect(update.mock.calls[0][0].data.status).toBe('PARTIAL');
    const before = Date.now();
    await service.cleanup();
    const cutoff = deleteMany.mock.calls[0][0].where.startedAt.lt.getTime();
    expect(cutoff).toBeGreaterThanOrEqual(before - 30 * 86400000);
    expect(cutoff).toBeLessThanOrEqual(Date.now() - 30 * 86400000);
  });
});
