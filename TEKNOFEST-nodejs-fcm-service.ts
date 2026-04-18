/**
 * Firebase Cloud Messaging (FCM) Service
 * Push Notification Gönderimi
 * 
 * KRITIK: Şoför rota aktif ettiğinde yolculara bildirim
 */

import admin from 'firebase-admin';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { logger } from '../../shared/utils/logger.util';

export interface RouteActivatedNotificationPayload {
  userId: string;
  fcmToken: string;
  tripId: string;
  routeName: string;
  driverName: string;
  estimatedArrival: Timestamp;
}

export interface TripUpdateNotificationPayload {
  userId: string;
  fcmToken: string;
  tripId: string;
  message: string;
  type: 'approaching_stop' | 'delay' | 'completed';
}

export class NotificationService {
  private db = getFirestore();
  
  /**
   * Rota Aktif Edildi Bildirimi
   * Yolculara: "Servisiniz yola çıktı! Canlı takip başladı."
   */
  async sendRouteActivatedNotification(
    payload: RouteActivatedNotificationPayload
  ): Promise<void> {
    try {
      const { userId, fcmToken, tripId, routeName, driverName, estimatedArrival } = payload;
      
      const message = {
        token: fcmToken,
        notification: {
          title: '🚍 Servisiniz Yola Çıktı!',
          body: `${routeName} rotasında ${driverName} yola çıktı. Canlı takip başladı.`
        },
        data: {
          type: 'route_activated',
          tripId,
          routeName,
          action: 'open_tracking'  // Deep link action
        },
        android: {
          priority: 'high' as const,
          notification: {
            sound: 'default',
            channelId: 'trip_updates',
            icon: 'ic_notification'
          }
        },
        apns: {
          payload: {
            aps: {
              sound: 'default',
              badge: 1,
              'content-available': 1
            }
          }
        }
      };
      
      // FCM gönder
      const response = await admin.messaging().send(message);
      
      logger.info(`✅ FCM sent: ${response}, User: ${userId}`);
      
      // Notification kaydını Firestore'a yaz
      await this.saveNotificationToFirestore({
        userId,
        type: 'route_activated',
        title: message.notification!.title,
        body: message.notification!.body,
        data: { tripId, routeName },
        fcmMessageId: response,
        fcmToken,
        isSent: true,
        sentAt: Timestamp.now()
      });
      
    } catch (error) {
      logger.error(`❌ FCM send failed: ${payload.userId}`, error);
      
      // Hata kaydını Firestore'a yaz
      await this.saveNotificationToFirestore({
        userId: payload.userId,
        type: 'route_activated',
        title: 'Servisiniz Yola Çıktı',
        body: 'Notification failed',
        data: { tripId: payload.tripId },
        fcmToken: payload.fcmToken,
        isSent: false
      });
      
      throw error;
    }
  }
  
  /**
   * Sefer Güncelleme Bildirimi
   */
  async sendTripUpdateNotification(
    payload: TripUpdateNotificationPayload
  ): Promise<void> {
    try {
      const { userId, fcmToken, tripId, message, type } = payload;
      
      const titles = {
        approaching_stop: '📍 Durağınıza Yaklaşıyor',
        delay: '⏰ Sefer Gecikti',
        completed: '✅ Sefer Tamamlandı'
      };
      
      const fcmMessage = {
        token: fcmToken,
        notification: {
          title: titles[type],
          body: message
        },
        data: {
          type,
          tripId,
          action: type === 'approaching_stop' ? 'prepare_checkin' : 'open_app'
        },
        android: {
          priority: 'high' as const,
          notification: {
            sound: 'default',
            channelId: 'trip_updates'
          }
        }
      };
      
      const response = await admin.messaging().send(fcmMessage);
      
      logger.info(`✅ Trip update notification sent: ${response}, User: ${userId}`);
      
      await this.saveNotificationToFirestore({
        userId,
        type,
        title: titles[type],
        body: message,
        data: { tripId },
        fcmMessageId: response,
        fcmToken,
        isSent: true,
        sentAt: Timestamp.now()
      });
      
    } catch (error) {
      logger.error(`❌ Trip update notification failed: ${payload.userId}`, error);
      throw error;
    }
  }
  
  /**
   * Toplu Bildirim Gönderimi (Multicast)
   */
  async sendMulticastNotification(
    tokens: string[],
    notification: { title: string; body: string },
    data?: Record<string, string>
  ): Promise<{ successCount: number; failureCount: number }> {
    try {
      const message = {
        tokens,
        notification,
        data,
        android: {
          priority: 'high' as const
        }
      };
      
      const response = await admin.messaging().sendEachForMulticast(message);
      
      logger.info(
        `✅ Multicast sent: Success=${response.successCount}, ` +
        `Failure=${response.failureCount}`
      );
      
      return {
        successCount: response.successCount,
        failureCount: response.failureCount
      };
      
    } catch (error) {
      logger.error('❌ Multicast notification failed', error);
      throw error;
    }
  }
  
  /**
   * Firestore'a notification kaydı yaz
   */
  private async saveNotificationToFirestore(notification: {
    userId: string;
    type: string;
    title: string;
    body: string;
    data?: Record<string, any>;
    fcmMessageId?: string;
    fcmToken?: string;
    isSent: boolean;
    sentAt?: Timestamp;
  }): Promise<void> {
    try {
      await this.db.collection('notifications').add({
        notificationId: `notif_${Date.now()}`,
        ...notification,
        isRead: false,
        createdAt: Timestamp.now()
      });
    } catch (error) {
      logger.error('❌ Failed to save notification to Firestore', error);
    }
  }
  
  /**
   * Topic'e bildirim gönder (Örn: tüm yolculara)
   */
  async sendToTopic(
    topic: string,
    notification: { title: string; body: string },
    data?: Record<string, string>
  ): Promise<string> {
    try {
      const message = {
        topic,
        notification,
        data,
        android: {
          priority: 'high' as const
        }
      };
      
      const response = await admin.messaging().send(message);
      
      logger.info(`✅ Topic notification sent: ${topic}, MessageId: ${response}`);
      
      return response;
      
    } catch (error) {
      logger.error(`❌ Topic notification failed: ${topic}`, error);
      throw error;
    }
  }
}
