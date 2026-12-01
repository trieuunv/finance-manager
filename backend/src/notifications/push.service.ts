import { Injectable } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { applicationDefault, getApps, initializeApp } from 'firebase-admin/app';
import { getMessaging } from 'firebase-admin/messaging';

export type PushResult = 'SENT' | 'EXPIRED' | 'RETRY' | 'UNKNOWN' | 'UNCONFIGURED';
@Injectable()
export class PushService {
  constructor(private config: ConfigService) {}
  get configured() { return this.config.get('FCM_ENABLED') === 'true'; }
  async send(token: string, data: { eventKey: string; userId: string; category: string; localId: number }): Promise<PushResult> {
    if (!this.configured) return 'UNCONFIGURED';
    try {
      const app = getApps().find(app => app.name === 'finance-notifications') ?? initializeApp({ credential: applicationDefault(), projectId: this.config.get<string>('FCM_PROJECT_ID') }, 'finance-notifications');
      // No amount, counterparty, bill title or authentication credential is sent to a lock screen.
      await getMessaging(app).send({
        token,
        notification: { title: 'Finance Manager', body: 'Bạn có lời nhắc mới. Mở ứng dụng để xem chi tiết.' },
        data: { eventKey: data.eventKey, userId: data.userId, category: data.category, localId: String(data.localId) },
        android: { collapseKey: data.eventKey, priority: 'high', ttl: 24 * 60 * 60 * 1000, notification: { tag: data.eventKey, channelId: 'finance_reminders' } },
        apns: { headers: { 'apns-collapse-id': data.eventKey, 'apns-expiration': String(Math.floor(Date.now() / 1000) + 86400) }, payload: { aps: { sound: 'default' } } },
        webpush: { notification: { tag: data.eventKey, renotify: false } },
      });
      return 'SENT';
    } catch (error) {
      const code = (error as { code?: string }).code;
      if (['messaging/registration-token-not-registered', 'messaging/invalid-registration-token'].includes(code ?? '')) return 'EXPIRED';
      // Retry only explicit provider rejections; an unknown network outcome might already be delivered.
      if (['messaging/server-unavailable', 'messaging/quota-exceeded', 'messaging/message-rate-exceeded'].includes(code ?? '')) return 'RETRY';
      return 'UNKNOWN';
    }
  }
}
