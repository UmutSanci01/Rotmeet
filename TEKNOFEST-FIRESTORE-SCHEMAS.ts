/**
 * ROTMEET (MEETRA) - TEKNOFEST Firestore Database Schemas
 * Clean Architecture + Domain-Driven Design
 * 
 * KRITIK ALANLAR:
 * - Elevation & Slope Grade (Yokuş analizi için)
 * - BLE/NFC/OBD-II IoT cihaz bilgileri
 * - Real-time trip status ve location streaming
 * - Route activation state
 */

import { Timestamp, GeoPoint } from 'firebase-admin/firestore';

// ==================== ENUMS ====================

export enum UserRole {
  ADMIN = 'admin',
  DRIVER = 'driver',
  PASSENGER = 'passenger',
  PARENT = 'parent'  // Veli/İzleyici rol
}

export enum TripStatus {
  SCHEDULED = 'scheduled',        // Planlanmış
  ROUTE_ACTIVATED = 'route_activated',  // Şoför rotayı aktif etti (KRITIK)
  IN_PROGRESS = 'in_progress',    // Sefer başladı
  COMPLETED = 'completed',
  CANCELLED = 'cancelled',
  EMERGENCY = 'emergency'         // Acil durum (ACO devreye girer)
}

export enum CheckInMethod {
  BLE_AUTO = 'ble_auto',          // Hands-free BLE beacon
  NFC_MANUAL = 'nfc_manual',      // NFC tag
  QR_CODE = 'qr_code',
  DRIVER_MANUAL = 'driver_manual' // Şoför manuel onay
}

export enum VehicleStatus {
  ACTIVE = 'active',
  MAINTENANCE = 'maintenance',
  INACTIVE = 'inactive',
  IN_TRIP = 'in_trip'
}

export enum NotificationType {
  ROUTE_ACTIVATED = 'route_activated',      // Rota aktif edildi
  TRIP_STARTED = 'trip_started',
  APPROACHING_STOP = 'approaching_stop',    // Durağa yaklaşıyor
  CHECK_IN_REMINDER = 'check_in_reminder',
  TRIP_DELAY = 'trip_delay',
  TRIP_COMPLETED = 'trip_completed',
  EMERGENCY_ALERT = 'emergency_alert'
}

// ==================== USERS Collection ====================

export interface User {
  uid: string;                    // Firebase Auth UID
  email: string;
  name: string;
  phone?: string;
  photoURL?: string;
  role: UserRole;
  
  // Adres bilgileri (Google Places API ile)
  addresses?: {
    home?: Address;
    work?: Address;
    custom?: Address[];
  };
  
  // IoT Cihaz bilgileri
  iotDevices?: {
    nfcCardId?: string;           // NFC kart UID
    mobileDeviceId?: string;      // BLE broadcast UUID
    fcmToken?: string;            // Firebase Cloud Messaging token (KRITIK)
  };
  
  // Şoför özellikleri
  driverProfile?: {
    licenseNumber: string;
    licenseExpiryDate: Timestamp;
    assignedVehicleIds: string[]; // Atanmış araç ID'leri
    maxWorkingHours: number;      // Günlük max çalışma saati
    breakDuration: number;        // Mola süresi (dakika)
  };
  
  // Yolcu özellikleri
  passengerProfile?: {
    defaultMeetingPointId?: string;
    preferences?: {
      notifyBeforeMinutes: number;  // Kaç dakika önce bildirim
      autoCheckIn: boolean;         // BLE otomatik check-in
    };
  };
  
  // Veli özellikleri
  parentProfile?: {
    childrenIds: string[];        // İzlediği yolcu UID'leri
  };
  
  // Durum
  isActive: boolean;
  isOnline?: boolean;             // Real-time presence
  lastSeen?: Timestamp;
  
  // Metadata
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

export interface Address {
  address: string;                // Tam adres metni
  coordinates: GeoPoint;
  elevation?: number;             // Metre (Elevation API'den)
  slopeGrade?: number;            // Eğim yüzdesi
  placeId?: string;               // Google Places ID
}

// ==================== VEHICLES Collection ====================

export interface Vehicle {
  vehicleId: string;              // Primary key
  licensePlate: string;
  brand: string;                  // Marka (Mercedes, Ford, vb.)
  model: string;                  // Model
  year: number;
  capacity: number;               // Maksimum yolcu kapasitesi
  
  // IoT Donanım Konfigürasyonu
  iotDevices: {
    // BLE Beacon (otomatik check-in için)
    bleBeacon?: {
      uuid: string;               // iBeacon UUID
      major: number;
      minor: number;
      macAddress: string;
      txPower: number;            // dBm cinsinden broadcast gücü
      batteryLevel?: number;      // Pil seviyesi
    };
    
    // NFC Okuyucu (fallback check-in için)
    nfcReader?: {
      deviceId: string;
      serialNumber: string;
      firmwareVersion?: string;
    };
    
    // OBD-II Telematics (araç telemetri verisi)
    obdDevice?: {
      deviceId: string;
      macAddress: string;
      protocol: string;           // CAN, ISO9141-2, vb.
      supportedPIDs?: string[];   // Desteklenen OBD parametreleri
    };
    
    // GPS Tracker
    gpsTracker?: {
      imei: string;
      simNumber?: string;
      provider: string;           // Cihaz sağlayıcı
    };
  };
  
  // Araç Durumu
  status: VehicleStatus;
  currentDriverId?: string;       // Aktif şoför
  currentTripId?: string;         // Aktif sefer
  currentLocation?: GeoPoint;     // Son bilinen konum
  
  // Bakım ve Operasyonel Bilgi
  maintenance: {
    lastMaintenanceDate?: Timestamp;
    nextMaintenanceDate?: Timestamp;
    nextMaintenanceKm?: number;
    currentOdometerKm: number;
  };
  
  // Metadata
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

// ==================== ROUTES Collection ====================

export interface Route {
  routeId: string;                // Primary key
  name: string;                   // "Kadıköy - Levent Sabah"
  description?: string;
  
  // Dinamik Meeting Points (Akıllı Buluşma Noktaları)
  meetingPoints: MeetingPoint[];
  
  // Optimized Route Segments (OSRM'den gelen polyline)
  segments: RouteSegment[];
  
  // Rota Özellikleri
  totalDistance: number;          // Metre
  estimatedDuration: number;      // Saniye
  maxElevationGain: number;       // Toplam tırmanış (KRITIK: Elevation API)
  averageSlope: number;           // Ortalama eğim yüzdesi
  
  // Zaman Çizelgesi
  schedule: {
    dayOfWeek: number[];          // 0-6 (Pazar-Cumartesi)
    departureTime: string;        // "07:30" (HH:mm)
    arrivalTime: string;          // "09:00"
    isRecurring: boolean;         // Tekrarlayan mı?
    exceptions?: Timestamp[];     // İstisna tarihler (tatil günleri)
  };
  
  // Kapasite ve Kısıtlar
  maxPassengers: number;
  maxWaitingTimeMinutes: number;  // Max bekleme süresi (ALNS kısıtı)
  
  // Atamalar
  assignedVehicleIds: string[];   // Atanmış araçlar
  assignedDriverIds: string[];    // Atanmış şoförler
  plannedPassengerIds: string[];  // Planlı yolcular
  
  // Optimizasyon Metadata (Python mikroservis sonucu)
  optimizationMetadata?: {
    algorithm: 'ALNS' | 'MILP' | 'ACO';
    lastOptimizedAt: Timestamp;
    objectiveValue: number;       // Toplam maliyet (mesafe + zaman)
    constraintsSatisfied: boolean;
    computationTimeMs: number;    // Hesaplama süresi
  };
  
  // Durum
  isActive: boolean;
  isArchived: boolean;
  
  // Metadata
  createdBy: string;              // Admin UID
  createdAt: Timestamp;
  updatedAt: Timestamp;
}

// ==================== MEETING POINTS (Sub-collection veya Embedded) ====================

export interface MeetingPoint {
  pointId: string;                // Unique ID
  name: string;                   // "Kadıköy İskele"
  description?: string;
  
  // Konum Bilgisi
  coordinates: GeoPoint;
  
  // Elevation Analizi (KRITIK ÖZELLIK)
  elevation: number;              // Metre (Google Elevation API)
  slopeGrade: number;             // Eğim yüzdesi (pozitif: yokuş, negatif: iniş)
  walkingDistance?: number;       // Yolcuların ortalama yürüme mesafesi (metre)
  
  // Meeting Point Tipi
  isPickupPoint: boolean;         // Biniş noktası mı?
  isDropoffPoint: boolean;        // İniş noktası mı?
  
  // Zaman Kısıtları
  expectedArrivalTime?: Timestamp;
  arrivalTimeWindow?: {
    earliest: Timestamp;
    latest: Timestamp;
  };
  
  // Dinamik Yolcu Ataması
  assignedPassengerIds: string[]; // Bu noktadan binecek/inecek yolcular
  
  // Erişilebilirlik
  accessibility?: {
    isWheelchairAccessible: boolean;
    hasParking: boolean;
    hasShelter: boolean;          // Barınak var mı?
  };
  
  // Sıralama (rota üzerindeki sıra)
  sequenceOrder: number;          // 1, 2, 3, ...
}

// ==================== ROUTE SEGMENTS ====================

export interface RouteSegment {
  segmentId: string;
  startPointId: string;           // Meeting point ID
  endPointId: string;
  
  // Geometri
  startCoordinates: GeoPoint;
  endCoordinates: GeoPoint;
  polyline: GeoPoint[];           // Detaylı rota çizgisi (OSRM)
  encodedPolyline?: string;       // Google Maps encoded polyline
  
  // Metrikler
  distance: number;               // Metre
  duration: number;               // Saniye
  averageSlope: number;           // Ortalama eğim
  maxSlope: number;               // Maksimum eğim
  
  // Trafik Bilgisi (Opsiyonel)
  trafficLevel?: 'low' | 'medium' | 'high';
  expectedDelay?: number;         // Saniye
}

// ==================== TRIPS Collection ====================

export interface Trip {
  tripId: string;                 // Primary key
  routeId: string;                // Routes collection reference
  vehicleId: string;
  driverId: string;
  
  status: TripStatus;             // KRITIK: Route activation tracking
  
  // Zaman Bilgisi
  scheduledDepartureTime: Timestamp;
  actualDepartureTime?: Timestamp;
  scheduledArrivalTime: Timestamp;
  actualArrivalTime?: Timestamp;
  
  // Yolcu Bilgileri
  plannedPassengerIds: string[];
  checkedInPassengerIds: string[];      // Check-in yapmış yolcular
  noShowPassengerIds: string[];         // Gelmeyenler
  
  // Check-in Logları
  checkInLogs: CheckInLog[];
  
  // Canlı Konum Takibi (KRITIK: Real-time tracking)
  currentLocation?: LiveVehicleData;
  locationHistory: LiveVehicleData[];   // Son 100 konum (efficiency için limit)
  
  // Dinamik Rota Değişiklikleri
  routeDeviations?: RouteDeviation[];
  
  // Performans Metrikleri
  metrics?: TripMetrics;
  
  // Acil Durum
  emergencyAlert?: EmergencyAlert;
  
  // Route Activation Info (KRITIK)
  routeActivation?: {
    activatedAt: Timestamp;
    activatedBy: string;          // Driver UID
    notificationsSent: number;    // Kaç yolcuya bildirim gönderildi
    passengersNotified: string[]; // Bildirim alan yolcular
  };
  
  // Metadata
  createdAt: Timestamp;
  updatedAt: Timestamp;
  completedAt?: Timestamp;
}

// ==================== CHECK-IN LOGS ====================

export interface CheckInLog {
  logId: string;
  passengerId: string;
  meetingPointId: string;
  
  // Check-in Detayları
  method: CheckInMethod;
  timestamp: Timestamp;
  
  // IoT Veri
  bleBeaconData?: {
    uuid: string;
    rssi: number;                 // Signal strength (dBm)
    distance: number;             // Tahmini mesafe (metre)
    accuracy: number;             // 0-1 arası doğruluk
  };
  
  nfcData?: {
    cardId: string;
    readerDeviceId: string;
  };
  
  qrCodeData?: {
    qrCode: string;
  };
  
  // Konum Doğrulama
  passengerLocation?: GeoPoint;
  vehicleLocation?: GeoPoint;
  distanceFromVehicle?: number;   // Metre
  
  // Doğrulama Sonucu
  isValid: boolean;
  validationReason?: string;      // Başarısız ise nedeni
  
  // Metadata
  createdAt: Timestamp;
}

// ==================== LIVE VEHICLE DATA ====================

export interface LiveVehicleData {
  timestamp: Timestamp;
  position: GeoPoint;
  
  // Hareket Bilgisi
  speed: number;                  // km/h
  heading: number;                // Derece (0-359)
  altitude?: number;              // Metre
  accuracy?: number;              // GPS doğruluğu (metre)
  
  // OBD-II Telemetri (Opsiyonel)
  obdData?: {
    rpm?: number;
    speed?: number;               // OBD'den gelen hız
    fuelLevel?: number;           // Yüzde
    engineTemp?: number;          // Celsius
    engineLoad?: number;          // Yüzde
    diagnosticCodes?: string[];   // DTC kodları
  };
  
  // Sürücü Davranışı Analizi
  driverBehavior?: {
    harshBraking: boolean;
    rapidAcceleration: boolean;
    sharpTurning: boolean;
    speedingViolation: boolean;
  };
}

// ==================== ROUTE DEVIATIONS ====================

export interface RouteDeviation {
  deviationId: string;
  timestamp: Timestamp;
  reason: 'traffic' | 'accident' | 'emergency' | 'manual' | 'weather';
  
  // Yeni Rota (ACO ile oluşturulmuş)
  newSegments: RouteSegment[];
  newMeetingPoints?: MeetingPoint[];
  
  // Metrikler
  additionalDistance: number;     // Ek mesafe (metre)
  additionalDuration: number;     // Ek süre (saniye)
  
  // Approvals
  approvedBy?: string;            // Admin/Driver UID
  notifiedPassengers: boolean;    // Yolculara bildirim gönderildi mi?
}

// ==================== TRIP METRICS ====================

export interface TripMetrics {
  totalDistanceTraveled: number;  // Metre
  totalDurationMinutes: number;
  averageSpeed: number;           // km/h
  maxSpeed: number;
  
  // Yolcu metrikleri
  totalPassengers: number;
  checkedInPassengers: number;
  noShowPassengers: number;
  
  // Yakıt ve çevre
  estimatedFuelConsumed?: number; // Litre
  estimatedCO2Emissions?: number; // kg
  
  // Zaman performansı
  onTimePerformance: number;      // Yüzde (0-100)
  delayMinutes: number;           // Gecikme süresi
  
  // Maliyet
  estimatedCost?: number;         // TL
}

// ==================== EMERGENCY ALERT ====================

export interface EmergencyAlert {
  alertId: string;
  isActive: boolean;
  type: 'accident' | 'breakdown' | 'medical' | 'security' | 'weather';
  severity: 'low' | 'medium' | 'high' | 'critical';
  
  // Detaylar
  description: string;
  location: GeoPoint;
  
  // Bildirimler
  reportedAt: Timestamp;
  reportedBy: string;             // Driver/Passenger UID
  notifiedAuthorities: boolean;   // Yetkililere bildirildi mi?
  
  // Çözüm
  resolvedAt?: Timestamp;
  resolvedBy?: string;
  resolution?: string;
  
  // ACO Re-optimization
  reOptimizationTriggered: boolean;
  alternativeRouteGenerated: boolean;
}

// ==================== NOTIFICATIONS Collection ====================

export interface Notification {
  notificationId: string;
  userId: string;                 // Hedef kullanıcı
  type: NotificationType;
  
  // İçerik
  title: string;
  body: string;
  imageUrl?: string;
  
  // Veri (deep linking için)
  data?: {
    tripId?: string;
    routeId?: string;
    meetingPointId?: string;
    action?: string;              // 'open_tracking', 'check_in', vb.
  };
  
  // FCM
  fcmMessageId?: string;
  fcmToken?: string;
  
  // Durum
  isRead: boolean;
  isSent: boolean;
  sentAt?: Timestamp;
  readAt?: Timestamp;
  
  // Metadata
  createdAt: Timestamp;
}

// ==================== ANALYTICS Collection (Opsiyonel) ====================

export interface Analytics {
  analyticsId: string;
  period: 'daily' | 'weekly' | 'monthly';
  date: Timestamp;
  
  // Sefer istatistikleri
  totalTrips: number;
  completedTrips: number;
  cancelledTrips: number;
  emergencyTrips: number;
  
  // Yolcu istatistikleri
  totalPassengers: number;
  averagePassengersPerTrip: number;
  checkInRate: number;            // Yüzde
  noShowRate: number;
  
  // Performans
  averageOnTimePerformance: number; // Yüzde
  averageDelayMinutes: number;
  
  // Optimizasyon
  routesOptimized: number;
  alnsUsageCount: number;
  milpUsageCount: number;
  acoUsageCount: number;
  
  // Maliyet
  totalDistanceKm: number;
  totalFuelConsumed?: number;
  totalCost?: number;
}

// ==================== Firestore Collection Paths ====================

export const COLLECTIONS = {
  USERS: 'users',
  VEHICLES: 'vehicles',
  ROUTES: 'routes',
  TRIPS: 'trips',
  NOTIFICATIONS: 'notifications',
  ANALYTICS: 'analytics',
  
  // Sub-collections
  CHECK_IN_LOGS: 'checkInLogs',   // trips/{tripId}/checkInLogs
  LOCATION_HISTORY: 'locationHistory', // trips/{tripId}/locationHistory
} as const;

// ==================== Firestore Indexes (firestore.indexes.json) ====================

/**
 * GEREKLI COMPOSITE INDEXES:
 * 
 * 1. Trips - Status ve Zaman Sorgulama
 *    Collection: trips
 *    Fields: status (Ascending), scheduledDepartureTime (Ascending)
 * 
 * 2. Trips - Driver Bazlı Sorgulama
 *    Collection: trips
 *    Fields: driverId (Ascending), status (Ascending), scheduledDepartureTime (Descending)
 * 
 * 3. Users - Role ve Active Sorgulama
 *    Collection: users
 *    Fields: role (Ascending), isActive (Ascending)
 * 
 * 4. Notifications - User ve Okunmamış
 *    Collection: notifications
 *    Fields: userId (Ascending), isRead (Ascending), createdAt (Descending)
 * 
 * 5. Routes - Active ve Schedule
 *    Collection: routes
 *    Fields: isActive (Ascending), schedule.departureTime (Ascending)
 */
