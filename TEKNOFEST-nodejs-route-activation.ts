/**
 * Route Activation Service
 * KRITIK: Şoför rotayı aktif eder → Yolculara FCM bildirimi gönderilir
 * 
 * Flow:
 * 1. Driver calls POST /api/v1/trips/activate-route
 * 2. Trip status: SCHEDULED → ROUTE_ACTIVATED
 * 3. FCM push notifications to all assigned passengers
 * 4. WebSocket broadcast to connected clients
 * 5. Update Firebase realtime data
 */

import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { NotificationService } from '../notifications/notifications.service';
import { WebSocketService } from '../../services/websocket.service';
import { logger } from '../../shared/utils/logger.util';

export class RouteActivationService {
  private db = getFirestore();
  private notificationService: NotificationService;
  private wsService: WebSocketService;
  
  constructor(wsService: WebSocketService) {
    this.notificationService = new NotificationService();
    this.wsService = wsService;
  }
  
  /**
   * Activate Route - Şoför rotayı aktif eder
   * 
   * @param tripId - Trip document ID
   * @param driverId - Driver UID (authorization check)
   * @returns Activation result with notification count
   */
  async activateRoute(tripId: string, driverId: string): Promise<{
    success: boolean;
    tripId: string;
    status: string;
    notificationsSent: number;
    passengersNotified: string[];
  }> {
    try {
      logger.info(`🚀 Route activation initiated: Trip=${tripId}, Driver=${driverId}`);
      
      // 1. Trip dokümanını al
      const tripRef = this.db.collection('trips').doc(tripId);
      const tripDoc = await tripRef.get();
      
      if (!tripDoc.exists) {
        throw new Error('Trip not found');
      }
      
      const tripData = tripDoc.data()!;
      
      // 2. Authorization check
      if (tripData.driverId !== driverId) {
        throw new Error('Unauthorized: Driver not assigned to this trip');
      }
      
      // 3. Status check
      if (tripData.status !== 'scheduled') {
        throw new Error(`Cannot activate trip in status: ${tripData.status}`);
      }
      
      // 4. Yolcuların FCM token'larını al
      const passengerIds: string[] = tripData.plannedPassengerIds || [];
      const passengersNotified: string[] = [];
      
      const passengerTokens = await this.getPassengerFCMTokens(passengerIds);
      
      // 5. Trip status'ü güncelle: ROUTE_ACTIVATED
      await tripRef.update({
        status: 'route_activated',
        routeActivation: {
          activatedAt: Timestamp.now(),
          activatedBy: driverId,
          notificationsSent: passengerTokens.length,
          passengersNotified: passengerIds
        },
        updatedAt: Timestamp.now()
      });
      
      logger.info(`✅ Trip status updated: ${tripId} → ROUTE_ACTIVATED`);
      
      // 6. FCM Push Notifications gönder (paralel)
      const notificationPromises = passengerTokens.map(async ({ userId, fcmToken }) => {
        try {
          await this.notificationService.sendRouteActivatedNotification({
            userId,
            fcmToken,
            tripId,
            routeName: tripData.routeName || 'Your Route',
            driverName: tripData.driverName || 'Driver',
            estimatedArrival: tripData.scheduledArrivalTime
          });
          
          passengersNotified.push(userId);
          logger.debug(`📲 Notification sent to passenger: ${userId}`);
        } catch (error) {
          logger.error(`❌ Failed to send notification to ${userId}:`, error);
        }
      });
      
      await Promise.allSettled(notificationPromises);
      
      // 7. WebSocket broadcast (real-time update)
      this.wsService.broadcastTripUpdate(tripId, {
        type: 'route_activated',
        tripId,
        status: 'route_activated',
        activatedAt: new Date().toISOString()
      });
      
      logger.info(
        `✅ Route activation completed: Trip=${tripId}, ` +
        `Notifications sent=${passengersNotified.length}/${passengerIds.length}`
      );
      
      return {
        success: true,
        tripId,
        status: 'route_activated',
        notificationsSent: passengersNotified.length,
        passengersNotified
      };
      
    } catch (error) {
      logger.error(`❌ Route activation failed: Trip=${tripId}`, error);
      throw error;
    }
  }
  
  /**
   * Get FCM tokens for passengers
   */
  private async getPassengerFCMTokens(
    passengerIds: string[]
  ): Promise<Array<{ userId: string; fcmToken: string }>> {
    const tokens: Array<{ userId: string; fcmToken: string }> = [];
    
    // Batch read passengers
    const passengerRefs = passengerIds.map(id => this.db.collection('users').doc(id));
    const passengerDocs = await this.db.getAll(...passengerRefs);
    
    for (const doc of passengerDocs) {
      if (doc.exists) {
        const data = doc.data()!;
        const fcmToken = data.iotDevices?.fcmToken;
        
        if (fcmToken) {
          tokens.push({
            userId: doc.id,
            fcmToken
          });
        } else {
          logger.warn(`⚠️ Passenger ${doc.id} has no FCM token`);
        }
      }
    }
    
    return tokens;
  }
  
  /**
   * Deactivate Route (sefer tamamlandı veya iptal)
   */
  async deactivateRoute(tripId: string, reason: 'completed' | 'cancelled'): Promise<void> {
    try {
      const tripRef = this.db.collection('trips').doc(tripId);
      
      await tripRef.update({
        status: reason,
        updatedAt: Timestamp.now(),
        ...(reason === 'completed' && { completedAt: Timestamp.now() })
      });
      
      // WebSocket broadcast
      this.wsService.broadcastTripUpdate(tripId, {
        type: 'trip_' + reason,
        tripId,
        status: reason
      });
      
      logger.info(`✅ Route deactivated: Trip=${tripId}, Reason=${reason}`);
      
    } catch (error) {
      logger.error(`❌ Route deactivation failed: Trip=${tripId}`, error);
      throw error;
    }
  }
  
  /**
   * Start Trip (sefer fiilen başladı)
   */
  async startTrip(tripId: string, driverId: string): Promise<void> {
    try {
      const tripRef = this.db.collection('trips').doc(tripId);
      const tripDoc = await tripRef.get();
      
      if (!tripDoc.exists) {
        throw new Error('Trip not found');
      }
      
      const tripData = tripDoc.data()!;
      
      if (tripData.driverId !== driverId) {
        throw new Error('Unauthorized');
      }
      
      if (tripData.status !== 'route_activated') {
        throw new Error(`Cannot start trip in status: ${tripData.status}`);
      }
      
      await tripRef.update({
        status: 'in_progress',
        actualDepartureTime: Timestamp.now(),
        updatedAt: Timestamp.now()
      });
      
      // WebSocket broadcast
      this.wsService.broadcastTripUpdate(tripId, {
        type: 'trip_started',
        tripId,
        status: 'in_progress',
        departedAt: new Date().toISOString()
      });
      
      logger.info(`✅ Trip started: Trip=${tripId}`);
      
    } catch (error) {
      logger.error(`❌ Trip start failed: Trip=${tripId}`, error);
      throw error;
    }
  }
}
