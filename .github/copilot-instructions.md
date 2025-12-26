# Rotmeet AI Coding Guide

## Project Overview
**Rotmeet** is a Flutter/Dart real-time ride-sharing application with Firebase backend, featuring live vehicle tracking, ETA calculations, and driver-passenger communication.

## Architecture

### Core Components
- **Pages**: `user_page.dart` (passenger), `driver_page.dart` (driver), `admin/` (management)
- **Widgets**: `shared_map.dart` (flutter_map + OSM), `chat_panel.dart` (1-to-1 messaging)
- **Utils**: `rta_calculator.dart` (real-time ETA), `multi_stop_eta_calculator.dart` (optimized multi-passenger)

### Data Flow Pattern
```
Firebase Firestore (routes, live_locations, messages)
    ↓ Stream Subscriptions
State Management (StatefulWidget with setState)
    ↓ Real-time Updates
UI Layer (flutter_map, ExpansionTiles, Overlays)
```

## Critical Patterns

### 1. Real-Time ETA Calculation (RTA)
- **Location**: `lib/utils/rta_calculator.dart`
- **Algorithm**: Haversine distance + GPS-based speed tracking + 12-entry position history buffer
- Uses `Timer.periodic(3 seconds)` + Firebase Stream for dual update mechanism
- **Key Methods**:
  - `getNearestPointOnRoute()`: Finds vehicle's closest point on route polyline
  - `calculateRemainingDistance()`: Sums segment distances from current position to passenger stop
  - `calculateAverageSpeed()`: Prefers GPS speed (> 0.5 m/s), falls back to position history, defaults to 60 km/h
  - `calculateFullETA()`: Orchestrates all steps with extensive debug logging
- **Debug Pattern**: All methods print emoji-prefixed logs (🔍, ✅, ❌, ⚠️) for troubleshooting

### 2. Firebase Stream Management
```dart
// ALWAYS cancel subscriptions in dispose()
StreamSubscription<QuerySnapshot>? _liveLocationSubscription;

@override
void dispose() {
  _liveLocationSubscription?.cancel();
  _etaTimer?.cancel();
  super.dispose();
}

// Pattern: Use where() filters to reduce Firestore reads
_liveLocationSubscription = FirebaseFirestore.instance
  .collection('live_locations')
  .where('routeId', isEqualTo: _selectedRouteId)
  .where('driverUid', isEqualTo: driverUid)
  .limit(1)  // CRITICAL: Always limit(1) for single driver queries
  .snapshots()
  .listen((snapshot) { /* ... */ });
```

### 3. Map Integration (flutter_map)
- **Tile Provider**: OpenStreetMap with `CancellableNetworkTileProvider` for web performance
- **Route Polylines**: Fetched from OSRM (OpenStreetMap Routing Machine) API
- **Marker Builder Pattern**: `SharedMap` accepts `markerBuilder` callback for custom markers
- **Auto-centering**: Controlled via `autoCenter` flag and `_mapController.move()`

### 4. State Synchronization
```dart
// Pattern: Late initialization for expensive operations
late RTACalculator _rtaCalculator;

@override
void initState() {
  super.initState();
  _rtaCalculator = RTACalculator();  // Initialize once
  _loadMyLocation();  // Async data loading
}

// Pattern: mounted checks before setState after async
if (mounted) {
  setState(() { /* update state */ });
}
```

### 5. Multi-Stop Optimization
- **Location**: `lib/utils/multi_stop_eta_calculator.dart`
- **Key Innovation**: Single stream subscription shared across multiple passengers
- **Threshold-based Updates**: 10m movement threshold to skip unnecessary recalculations
- **Memory Caching**: Route points and stops cached in memory, loaded once on init
- **Cost Reduction**: Achieves 80%+ reduction in Firestore reads

## Firebase Schema

### Collections
```
routes/
  ├─ id, name
  ├─ stops[]: { id, name, position: GeoPoint, passengers: [userId] }
  └─ points[]: { position: GeoPoint } or { lat, lon }  // Route polyline

live_locations/
  ├─ driverUid, routeId
  ├─ position: GeoPoint
  └─ timestamp

messages/
  ├─ fromUserId, toUserId
  ├─ message, timestamp
  └─ read: bool

users/
  └─ name, role (driver/user/admin)
```

## Development Workflow

### Running the App
```bash
flutter run -d chrome  # Web debugging
flutter run -d windows  # Windows desktop
flutter run -d android  # Android emulator (requires Android Studio)
```

### Common Commands
```bash
flutter pub get              # Install dependencies
flutter clean               # Clear build cache
flutter analyze            # Static analysis
dart format lib/           # Format code
```

### Debugging ETA Issues
1. Check console for emoji debug logs (🔍 📍 🚗 ⏱️ ✅ ❌)
2. Verify `_myLocation`, `_currentLiveVehiclePos`, `_routePoints` are not null
3. Confirm Firebase stream is active: check `_liveLocationSubscription` state
4. Use `RTACalculator.printHistoryStatus()` to inspect position buffer
5. See [ETA_DEBUGGING_GUIDE.md](../ETA_DEBUGGING_GUIDE.md) for comprehensive scenarios

### Firebase Local Testing
```bash
# Install Firebase emulator suite first: npm install -g firebase-tools
firebase emulators:start  # Runs Firestore locally on port 8080
```

## Code Conventions

### Import Order
```dart
// 1. Flutter SDK
import 'package:flutter/material.dart';
// 2. External packages (alphabetical)
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';
// 3. Internal imports (relative paths)
import '../widgets/shared_map.dart';
import '../utils/rta_calculator.dart';
```

### Naming
- **State classes**: Suffix with `State` (e.g., `_UserPageState`)
- **Private members**: Prefix with `_` (e.g., `_etaTimer`)
- **Constants**: `camelCase` for static values in classes, `UPPER_SNAKE_CASE` for top-level
- **Firebase fields**: `camelCase` (e.g., `routeId`, `driverUid`)

### Error Handling
```dart
// Pattern: Try-catch with print debugging
try {
  final result = await someFutureCall();
  if (!mounted) return;
  setState(() { /* update */ });
} catch (e) {
  print('[ComponentName] ❌ Error: $e');
  // Optionally show SnackBar to user
}
```

## Key Files Reference
- **[ARCHITECTURE_DIAGRAMS.md](../ARCHITECTURE_DIAGRAMS.md)**: Visual flow charts for ETA system
- **[ETA_IMPLEMENTATION_SUMMARY.md](../ETA_IMPLEMENTATION_SUMMARY.md)**: Detailed RTA implementation history
- **[MULTI_STOP_ETA_GUIDE.md](../MULTI_STOP_ETA_GUIDE.md)**: Multi-passenger optimization guide
- **[ETA_QUICK_START.md](../ETA_QUICK_START.md)**: Fast onboarding for ETA features

## Common Tasks

### Adding a New Page
1. Create `lib/pages/new_page.dart` with `StatefulWidget`
2. Import in `main.dart` and add route (or use Navigator.push directly)
3. Follow existing pattern: Firebase streams in `initState()`, cleanup in `dispose()`

### Modifying ETA Logic
1. Changes go in `lib/utils/rta_calculator.dart`
2. Add debug prints with emojis for visibility
3. Update position history logic carefully (buffer size = 12)
4. Test with different speeds and route geometries

### Adding Firestore Collection
1. Update `firestore.rules` with security rules
2. Add collection access in relevant page (e.g., `user_page.dart`)
3. Use `.limit(1)` for single-document queries to minimize reads
4. Always check `doc.exists` before accessing `data()`

## Firebase Security Note
⚠️ **Current firestore.rules expire 2025-12-25** - implement proper security rules before production deployment!
