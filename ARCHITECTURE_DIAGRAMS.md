# 🏗️ ETA System Architecture Diagram

## High-Level Architecture

```
┌────────────────────────────────────────────────────────────────────┐
│                          USER PAGE (Main)                          │
├────────────────────────────────────────────────────────────────────┤
│                                                                    │
│  Route Selection                                                   │
│  └─> _selectRoute(routeId, stops, points)                         │
│      └─> _startEtaTimer()                                         │
│                                                                    │
│  ETA Timer Setup (_startEtaTimer)                                 │
│  ├─ Clear position history buffer                                 │
│  ├─ Call _updateEta() [IMMEDIATE]                                │
│  ├─ Stream: live_locations.snapshots()                           │
│  │  ├─ Extract position (GeoPoint)                               │
│  │  ├─ Call setState() [UPDATE UI]                              │
│  │  └─ Call _updateEta()                                         │
│  └─ Timer: periodic(3 seconds)                                   │
│     └─ Call _updateEta() [FALLBACK]                             │
│                                                                    │
│  ETA Calculation (_updateEta)                                     │
│  ├─ Validate: _myLocation not null                               │
│  ├─ Validate: _currentLiveVehiclePos not null                    │
│  ├─ Validate: _routePoints not empty                             │
│  ├─ Convert: _routePoints (Map) → List<LatLng>                   │
│  ├─ Call: RTACalculator.calculateFullETA()                       │
│  │  └─> [See RTACalculator flow below]                           │
│  ├─ Extract: eta, distance, speed                                │
│  ├─ Call: setState()                                             │
│  └─ Catch: Fallback to simple distance calc                      │
│                                                                    │
│  UI Update                                                        │
│  └─> ETA Overlay: "Araç → Size: X dk · Y km"                    │
│      Stop List: All stops with ETA values                        │
│                                                                    │
└────────────────────────────────────────────────────────────────────┘
        ↓ Reads/Writes                              ↓ Reads
┌──────────────────────────┐            ┌────────────────────────────┐
│   RTACalculator          │            │  Firebase Collections      │
│   (Calculation Engine)   │            │                            │
└──────────────────────────┘            └────────────────────────────┘
```

---

## RTACalculator Flow (Inside calculateFullETA)

```
RTACalculator.calculateFullETA(
  vehiclePos: LatLng,
  timestamp: DateTime,
  routePoints: List<LatLng>,
  passengerStop: LatLng
)
│
├─ Step 1: getNearestPointOnRoute()
│  ├─ Validate: routePoints not empty ✓
│  ├─ Calculate: distance from vehicle to each route point
│  └─ Return: nearest point, index, distance
│     └─> nearest_point_index = 12
│         nearest_distance = 0.05 km
│
├─ Step 2: calculateRemainingDistance()
│  ├─ Validate: index bounds (0 ≤ 12 < 45) ✓
│  ├─ Calculate: sum of segments[12..45]
│  │  ├─ Segment 12-13: 0.23 km
│  │  ├─ Segment 13-14: 0.34 km
│  │  └─ ... (continue)
│  ├─ Final segment: route_end → passenger_stop
│  └─ Return: total_remaining = 3.33 km
│
├─ Step 3: calculateAverageSpeed()
│  ├─ Check: Is GPS speed valid (> 0.5 m/s)?
│  │  ├─ YES → Use GPS speed
│  │  │   └─> speed = 60.0 km/h
│  │  └─ NO → Use position history
│  │      ├─ Get last 30-60s of positions (12 entries)
│  │      ├─ Calculate: (distance / time) → km/h
│  │      ├─ Filter: Reject if < 0 or > 150 km/h
│  │      └─> speed = 60.0 km/h (if all invalid)
│  └─ Return: speed = 60.0 km/h
│
├─ Step 4: calculateETA()
│  ├─ Validate: distance > 0 and speed > 0 ✓
│  ├─ Calculate: time_hours = distance / speed
│  │            = 3.33 km / 60 km/h
│  │            = 0.0555 hours
│  ├─ Convert: minutes = 0.0555 * 60 = 3.33 min
│  │           seconds = (3.33 - 3) * 60 = 20 sec
│  └─ Return: {
│              minutes: 3,
│              seconds: 20,
│              totalSeconds: 200,
│              formatted: "3d 20s"
│             }
│
└─ Return combined result:
   {
     eta: {minutes: 3, seconds: 20, ...},
     remainingDistance: 3.33,
     averageSpeed: 60.0,
     nearestPoint: LatLng(...),
     nearestPointIndex: 12
   }
```

---

## Data Flow Diagram

```
┌─────────────────────────────────────────────────────────────┐
│                    Firebase                                 │
├─────────────────────────────────────────────────────────────┤
│                                                              │
│  live_locations (Real-time updates)                        │
│  ├─ driverUid                                              │
│  ├─ routeId                                                │
│  ├─ position: GeoPoint {lat, lon}                          │
│  └─ timestamp                                              │
│                                                              │
│  routes (Static route data)                                │
│  ├─ id                                                     │
│  ├─ stops[]: {id, position, name}                          │
│  └─ points[]: {position or lat/lon}  ← polyline           │
│                                                              │
└─────────────────────────────────────────────────────────────┘
         ↓                                    ↓
    [Stream Listen]                    [Route Selection]
         ↓                                    ↓
┌──────────────────────────────────────────────────────────────┐
│              USER PAGE STATE VARIABLES                       │
├──────────────────────────────────────────────────────────────┤
│                                                               │
│  _myLocation: LatLng?                    ← User's stop      │
│  _currentLiveVehiclePos: LatLng?         ← Current position │
│  _selectedRouteId: String?               ← Selected route    │
│  _selectedStops: List<dynamic>           ← All stops        │
│  _routePoints: List<dynamic>             ← Route polyline   │
│  _etaMinutes: double?                    ← ⭐ ETA display  │
│  _etaDistanceKm: double?                 ← ⭐ Distance     │
│  _rtaCalculator: RTACalculator           ← Calculation     │
│  _etaTimer: Timer?                       ← Periodic timer  │
│  _liveLocationSubscription: ?            ← Stream sub.      │
│                                                               │
└──────────────────────────────────────────────────────────────┘
         ↓ Updates                          ↓
    [setState()]                      [ETA Overlay]
         ↓                                    ↓
    [UI Rebuild]                    "Araç → Size: X dk · Y km"
```

---

## State Machine Diagram

```
START
  │
  ├─ _loadMyLocation() [Get user's stop]
  │
  ├─ [Waiting for route selection]
  │  └─> User clicks route expansion
  │      └─> _selectRoute()
  │
  ├─ [Route Selected]
  │  ├─> _startEtaTimer() called
  │  │
  │  ├─ [Calculating Initial ETA]
  │  │  ├─> _updateEta() [immediate]
  │  │  │  └─> RTACalculator.calculateFullETA()
  │  │  │      └─> [ETA = X minutes]
  │  │  └─> setState() [UI shows ETA]
  │  │
  │  ├─ [Live Location Stream Connected]
  │  │  ├─ On each position update:
  │  │  │  ├─> Extract GeoPoint position
  │  │  │  ├─> setState() [Update _currentLiveVehiclePos]
  │  │  │  ├─> _updateEta() [Recalculate]
  │  │  │  └─> setState() [Update ETA overlay]
  │  │  │
  │  │  ├─ On stream error:
  │  │  │  └─> Log error, continue with periodic timer
  │  │  │
  │  │  └─ [Periodic Timer Fallback]
  │  │     ├─ Every 3 seconds:
  │  │     │  ├─> _updateEta() [Even if no stream update]
  │  │     │  └─> setState() [Keep ETA fresh]
  │  │
  │  └─ [Loop]
  │     ├─ Vehicle moves → Stream update → _updateEta()
  │     ├─ No vehicle update → Timer fires → _updateEta()
  │     └─ ETA updates every 1-3 seconds
  │
  └─ [Route Deselected]
     ├─> _stopEtaTimer() [Cancel stream + timer]
     ├─> Unsubscribe from live_locations
     └─ [Waiting for new route selection]
```

---

## Error Handling Decision Tree

```
_updateEta() called
│
├─ _myLocation == null?
│  ├─ YES → Return (log warning)
│  └─ NO → Continue
│
├─ _currentLiveVehiclePos == null?
│  ├─ YES → Return (log warning)
│  │        [UI shows "Araç konumu yükleniyor..."]
│  └─ NO → Continue
│
├─ _routePoints.isEmpty?
│  ├─ YES → Return (log warning)
│  └─ NO → Continue
│
├─ Convert _routePoints (Map) → List<LatLng>
│  ├─ For each point:
│  │  ├─ Has 'position' (GeoPoint)?
│  │  │  ├─ YES → Add to list ✓
│  │  │  └─ NO → Check 'lat'/'lon' fields
│  │  │         ├─ YES → Add to list ✓
│  │  │         └─ NO → Skip (log item error)
│  │
│  └─ Final list empty?
│     ├─ YES → Return (log error)
│     └─ NO → Continue
│
├─ Call RTACalculator.calculateFullETA()
│  │
│  ├─ getNearestPointOnRoute()
│  │  ├─ routePoints empty?
│  │  │  ├─ YES → Return default (log error)
│  │  │  └─ NO → Continue
│  │
│  ├─ calculateRemainingDistance()
│  │  ├─ index bounds OK?
│  │  │  ├─ NO → Return 0 (log error)
│  │  │  └─ YES → Continue
│  │
│  ├─ calculateAverageSpeed()
│  │  ├─ GPS speed valid (> 0.5)?
│  │  │  ├─ YES → Use it
│  │  │  └─ NO → Use position history
│  │  │         └─ Fallback: 60 km/h
│  │
│  └─ calculateETA()
│     └─ Return time estimate
│
├─ setState() with new ETA values
│  └─> [UI updates with new values]
│
└─ Catch any exceptions
   └─ Fallback: Simple distance / 60 km/h
      └─> setState() with fallback values
```

---

## Update Trigger Matrix

```
┌──────────────────────────────────────────────────────────────────┐
│                    WHEN DOES _updateEta() RUN?                  │
├──────────────────────────────────────────────────────────────────┤
│                                                                   │
│ Trigger 1: Route Selected                    [1 Time]           │
│ └─ _selectRoute() → _startEtaTimer()                             │
│    └─> _updateEta()  [IMMEDIATE]                                │
│    └─> ETA appears in 0-2 seconds ✓                             │
│                                                                   │
│ Trigger 2: Live Location Update              [Every 1-5s]       │
│ └─ live_locations.snapshots().listen()                          │
│    ├─ Position received from Firebase                           │
│    ├─ setState() [Update _currentLiveVehiclePos]                │
│    └─> _updateEta()  [ON ARRIVAL]                               │
│    └─> ETA updates within 1-2 seconds ✓                         │
│                                                                   │
│ Trigger 3: Periodic Timer                   [Every 3s]         │
│ └─ Timer.periodic(Duration(seconds: 3))                         │
│    └─> _updateEta()  [FALLBACK]                                 │
│    └─> ETA updates guaranteed even if no new live data ✓       │
│                                                                   │
│ Result: ETA guaranteed to update every 1-3 seconds              │
│                                                                   │
└──────────────────────────────────────────────────────────────────┘
```

---

## Speed Calculation Logic

```
Input: currentLocation, currentTimestamp, gpsSpeed

IF gpsSpeed != null AND gpsSpeed > 0.5 m/s:
│
├─ Convert to km/h: gpsSpeed * 3.6
├─ Return: gpsSpeed_kmh
└─ Debug: "🚗 GPS hızı kullanıldı"

ELSE (GPS speed null or too low):
│
├─ Get position_history[0..11] (12 entries, 30-60s)
│
├─ Calculate from history:
│  ├─ Get oldest position (entry[0])
│  ├─ Get newest position (entry[-1])
│  ├─ Get time delta: currentTimestamp - oldest_timestamp
│  ├─ Calculate: distance_km / (time_delta_seconds / 3600)
│  │
│  └─ Filter outliers:
│     ├─ IF calculated_speed < 0 OR > 150 km/h
│     │  └─ Skip this history, try again
│     └─ ELSE return calculated_speed
│
├─ If no valid history data:
├─ Return: 60 km/h (fallback)
└─ Debug: "📊 Konum geçmişinden: X km/h"
```

---

## Memory Management

```
┌─────────────────────────────────────────┐
│   Position History Circular Buffer      │
├─────────────────────────────────────────┤
│                                         │
│  Capacity: 12 entries                   │
│  Each entry: {LatLng, DateTime}        │
│  Memory: ~12 * (8 + 8 + 16 bytes) = 384 bytes
│                                         │
│  On each live location update:          │
│  ├─ Add new position to buffer[12]      │
│  ├─ Shift all entries down 1 position   │
│  └─ Drop oldest entry (entry[0])        │
│                                         │
│  Time span: 30-60 seconds (12 @ 2.5-5s) │
│                                         │
│  On route change:                       │
│  └─ clearPositionHistory() ← Resets     │
│                                         │
└─────────────────────────────────────────┘
```

---

## Compilation & Dependencies

```
┌──────────────────────────────────────────────────┐
│           COMPILATION STATUS: ✅ ZERO ERRORS     │
├──────────────────────────────────────────────────┤
│                                                  │
│ Files Checked:                                   │
│ ✅ lib/pages/user_page.dart (1211 lines)        │
│ ✅ lib/utils/rta_calculator.dart (550 lines)    │
│                                                  │
│ Dependencies Available:                          │
│ ✅ firebase_core                                 │
│ ✅ cloud_firestore                               │
│ ✅ google_maps_flutter                           │
│ ✅ latlong2                                      │
│ ✅ geolocator                                    │
│                                                  │
│ Imports Working:                                 │
│ ✅ 'package:latlong2/latlong.dart'              │
│ ✅ 'package:cloud_firestore/cloud_firestore'   │
│ ✅ 'package:flutter/material.dart'              │
│                                                  │
└──────────────────────────────────────────────────┘
```

---

**Architecture Version**: 1.0  
**Status**: ✅ Production Ready  
**Last Updated**: Message 17  
**Diagrams**: Comprehensive & Verified
