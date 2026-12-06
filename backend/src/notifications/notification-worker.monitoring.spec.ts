import { NotificationWorker } from './notification-worker.service';

jest.mock('./push.service', () => ({ PushService: class {} }));

describe('Notification worker monitoring', () => {
  function setup() {
    const prisma = {
      notificationDelivery: { updateMany: jest.fn() },
      user: {
        findMany: jest.fn().mockResolvedValue([{ id: 'a' }, { id: 'b' }]),
      },
    };
    const monitoring = {
      start: jest.fn().mockResolvedValue('run'),
      finish: jest.fn(),
    };
    const worker = new NotificationWorker(
      { prisma } as never,
      {} as never,
      monitoring as never,
    );
    return { prisma, monitoring, worker };
  }

  it('continues syncing other accounts and records partial failure', async () => {
    const { worker, monitoring } = setup();
    jest
      .spyOn(worker, 'processUser')
      .mockRejectedValueOnce(new Error('sensitive provider message'))
      .mockResolvedValueOnce(undefined);
    await worker.tick();
    expect(monitoring.finish).toHaveBeenCalledWith('run', {
      processed: 1,
      skipped: 0,
      failed: 1,
      errorCode: 'NOTIFICATION_SYNC_FAILED',
    });
  });

  it('records outer errors and releases the overlap guard', async () => {
    const { worker, prisma, monitoring } = setup();
    prisma.user.findMany.mockRejectedValueOnce(new Error('offline'));
    await expect(worker.tick()).rejects.toThrow('offline');
    expect(monitoring.finish).toHaveBeenCalledWith('run', {
      processed: 0,
      skipped: 0,
      failed: 1,
      errorCode: 'NOTIFICATION_SYNC_FAILED',
    });
    jest.spyOn(worker, 'processUser').mockResolvedValue(undefined);
    await worker.tick();
    expect(monitoring.start).toHaveBeenCalledTimes(2);
  });
});
