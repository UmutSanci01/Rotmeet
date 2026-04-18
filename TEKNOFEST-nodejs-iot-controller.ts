/**
 * IoT Controller - BLE/NFC/OBD-II Webhook Endpoints
 * Donanımlardan gelen verileri işler
 */

import { Request, Response, NextFunction } from 'express';
import { getFirestore, Timestamp, FieldValue } from 'firebase-admin/firestore';
import { logger } from '../../shared/utils/logger.util';
import { GeoUtils } from '../../shared/utils/geo.util';

export class IoTController {
  private db = getFirestore();
  private geoUtils = new GeoUtils();
  
  /**
   * BLE Beacon Auto Check-in
   * POST /api/v1/iot/checkin/ble
   * 
   * Body: {
   *   passengerId: string,
   *   vehicleId: string,
   *   tripId: string,
   *   beaconUuid: string,
   *   rssi: number,  // Signal strength
   *   distance: number,  // Estimated distance in meters
   *   passengerLocation?: GeoPoint
   * }
   */
  async handleBLECheckIn(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const {
        passengerId,
        vehicleId,
        tripId,
        beaconUuid,
        rssi,
        distance,
        passengerLocation,
        meetingPointId
      } = req.body;
      
      logger.info(`📡 BLE Check-in: Passenger=${passengerId}, Trip=${tripId}, RSSI=${rssi}`);
      
      // 1. Trip dokümanını al
      const tripRef = this.db.collection('trips').doc(tripId);
      const tripDoc = await tripRef.get();
      
      if (!tripDoc.exists) {
        res.status(404).json({ error: 'Trip not found' });
        return;
      }
      
      const tripData = tripDoc.data()!;
      
      // 2. Yolcu yetkilendirme kontrolü
      if (!tripData.plannedPassengerIds?.includes(passengerId)) {
        res.status(403).json({ error: 'Passenger not authorized for this trip' });
        return;
      }
      
      // 3. Zaten check-in yapmış mı?
      if (tripData.checkedInPassengerIds?.includes(passengerId)) {
        res.status(400).json({ 
          error: 'Passenger already checked in',
          alreadyCheckedIn: true
        });
        return;
      }
      
      // 4. RSSI threshold kontrolü (sinyal gücü)
      const MIN_RSSI = -75;  // dBm (adjust based on beacon)
      const isValidSignal = rssi > MIN_RSSI;
      
      // 5. Proximity kontrolü (araç mesafesi)
      const MAX_DISTANCE = 10;  // 10 metre
      const vehicleLocation = tripData.currentLocation?.position;
      let distanceFromVehicle = distance;
      
      if (passengerLocation && vehicleLocation) {
        distanceFromVehicle = this.geoUtils.haversineDistance(
          passengerLocation.latitude,
          passengerLocation.longitude,
          vehicleLocation.latitude,
          vehicleLocation.longitude
        );
      }
      
      const isNearVehicle = distanceFromVehicle < MAX_DISTANCE;
      const isValid = isValidSignal && isNearVehicle;
      
      // 6. Check-in log oluştur
      const checkInLog = {
        logId: `checkin_${Date.now()}`,
        passengerId,
        meetingPointId: meetingPointId || 'unknown',
        method: 'ble_auto',
        timestamp: Timestamp.now(),
        bleBeaconData: {
          uuid: beaconUuid,
          rssi,
          distance,
          accuracy: isValidSignal ? 0.8 : 0.3
        },
        passengerLocation,
        vehicleLocation,
        distanceFromVehicle,
        isValid,
        validationReason: !isValid ? 
          (!isValidSignal ? 'Weak signal' : 'Too far from vehicle') : undefined
      };
      
      // 7. Trip güncelle
      await tripRef.update({
        checkInLogs: FieldValue.arrayUnion(checkInLog),
        ...(isValid && {
          checkedInPassengerIds: FieldValue.arrayUnion(passengerId)
        }),
        updatedAt: Timestamp.now()
      });
      
      logger.info(
        `✅ BLE Check-in ${isValid ? 'SUCCESS' : 'FAILED'}: ` +
        `Passenger=${passengerId}, Valid=${isValid}, Distance=${distanceFromVehicle}m`
      );
      
      res.status(200).json({
        success: isValid,
        checkInLog,
        message: isValid ? 'Check-in successful' : checkInLog.validationReason
      });
      
    } catch (error) {
      logger.error('❌ BLE check-in error:', error);
      next(error);
    }
  }
  
  /**
   * NFC Manual Check-in
   * POST /api/v1/iot/checkin/nfc
   */
  async handleNFCCheckIn(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const {
        nfcCardId,
        vehicleId,
        tripId,
        readerDeviceId,
        meetingPointId
      } = req.body;
      
      logger.info(`💳 NFC Check-in: Card=${nfcCardId}, Trip=${tripId}`);
      
      // 1. NFC kart ID'den kullanıcı bul
      const usersSnapshot = await this.db
        .collection('users')
        .where('iotDevices.nfcCardId', '==', nfcCardId)
        .limit(1)
        .get();
      
      if (usersSnapshot.empty) {
        res.status(404).json({ error: 'NFC card not registered' });
        return;
      }
      
      const passengerId = usersSnapshot.docs[0].id;
      const passengerName = usersSnapshot.docs[0].data().name;
      
      // 2. Trip kontrolü
      const tripRef = this.db.collection('trips').doc(tripId);
      const tripDoc = await tripRef.get();
      
      if (!tripDoc.exists) {
        res.status(404).json({ error: 'Trip not found' });
        return;
      }
      
      const tripData = tripDoc.data()!;
      
      // 3. Yetkilendirme
      if (!tripData.plannedPassengerIds?.includes(passengerId)) {
        res.status(403).json({ error: 'Passenger not authorized' });
        return;
      }
      
      if (tripData.checkedInPassengerIds?.includes(passengerId)) {
        res.status(400).json({ error: 'Already checked in' });
        return;
      }
      
      // 4. Araç NFC okuyucu doğrulama
      const vehicleDoc = await this.db.collection('vehicles').doc(vehicleId).get();
      const vehicleData = vehicleDoc.data();
      
      if (vehicleData?.iotDevices?.nfcReader?.deviceId !== readerDeviceId) {
        res.status(403).json({ error: 'Invalid NFC reader device' });
        return;
      }
      
      // 5. Check-in log
      const checkInLog = {
        logId: `checkin_${Date.now()}`,
        passengerId,
        meetingPointId: meetingPointId || 'unknown',
        method: 'nfc_manual',
        timestamp: Timestamp.now(),
        nfcData: {
          cardId: nfcCardId,
          readerDeviceId
        },
        vehicleLocation: tripData.currentLocation?.position,
        distanceFromVehicle: 0.5,  // NFC requires close proximity
        isValid: true
      };
      
      // 6. Trip güncelle
      await tripRef.update({
        checkInLogs: FieldValue.arrayUnion(checkInLog),
        checkedInPassengerIds: FieldValue.arrayUnion(passengerId),
        updatedAt: Timestamp.now()
      });
      
      logger.info(`✅ NFC Check-in SUCCESS: Passenger=${passengerId}`);
      
      res.status(200).json({
        success: true,
        checkInLog,
        passengerName,
        message: 'Check-in successful'
      });
      
    } catch (error) {
      logger.error('❌ NFC check-in error:', error);
      next(error);
    }
  }
  
  /**
   * OBD-II Telemetri Data Webhook
   * POST /api/v1/iot/obd-data
   */
  async handleOBDData(req: Request, res: Response, next: NextFunction): Promise<void> {
    try {
      const {
        vehicleId,
        tripId,
        rpm,
        speed,
        fuelLevel,
        engineTemp,
        diagnosticCodes
      } = req.body;
      
      logger.debug(`🚗 OBD Data: Vehicle=${vehicleId}, RPM=${rpm}, Speed=${speed}`);
      
      const tripRef = this.db.collection('trips').doc(tripId);
      const tripDoc = await tripRef.get();
      
      if (!tripDoc.exists) {
        res.status(404).json({ error: 'Trip not found' });
        return;
      }
      
      // OBD verilerini currentLocation'a ekle
      const currentLocation = tripDoc.data()!.currentLocation || {};
      
      await tripRef.update({
        'currentLocation.obdData': {
          rpm,
          speed,
          fuelLevel,
          engineTemp,
          diagnosticCodes: diagnosticCodes || []
        },
        updatedAt: Timestamp.now()
      });
      
      logger.debug(`✅ OBD data updated: Vehicle=${vehicleId}`);
      
      res.status(200).json({ success: true });
      
    } catch (error) {
      logger.error('❌ OBD data error:', error);
      next(error);
    }
  }
}
