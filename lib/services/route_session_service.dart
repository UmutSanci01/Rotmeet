import 'package:cloud_firestore/cloud_firestore.dart';

class RouteSessionService {
  RouteSessionService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<void> startRoute({
    required String routeId,
    required String driverUid,
    required List<String> passengerUserIds,
    String? routeName,
  }) async {
    final sessionRef = _firestore.collection('route_sessions').doc(routeId);

    final uniquePassengerIds = passengerUserIds
        .toSet()
        .where((e) => e.isNotEmpty)
        .toList();

    await sessionRef.set({
      'routeId': routeId,
      'driverUid': driverUid,
      'passengerUserIds': uniquePassengerIds,
      'status': 'active',
      'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    final batch = _firestore.batch();
    for (final uid in uniquePassengerIds) {
      final notifRef = _firestore.collection('notifications').doc();
      batch.set(notifRef, {
        'userId': uid,
        'routeId': routeId,
        'type': 'route_started',
        'title': 'Servis Bilgisi',
        'message': '${routeName ?? "Servis"} rotaya başladı',
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> completeRoute({required String routeId}) async {
    await _firestore.collection('route_sessions').doc(routeId).set({
      'status': 'completed',
      'completedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }
}
