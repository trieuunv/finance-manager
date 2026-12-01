import { Module } from '@nestjs/common';
import { NotificationsController } from './notifications.controller';
import { NotificationsService } from './notifications.service';
import { NotificationWorker } from './notification-worker.service';
import { PushService } from './push.service';

@Module({ controllers: [NotificationsController], providers: [NotificationsService, NotificationWorker, PushService], exports: [NotificationsService] })
export class NotificationsModule {}
