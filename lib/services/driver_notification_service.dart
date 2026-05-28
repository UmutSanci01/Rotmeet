// ignore_for_file: avoid_print

import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/driver_notification.dart';

class DriverNotificationService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String _collectionName = 'notifications';

  /// Şoförün yolcuya bildirim göndermesi
  Future<void> sendNotification(String receiverUserId, String message) async {
    try {
      await _firestore.collection(_collectionName).add({
        'receiverUserId': receiverUserId,
        'message': message,
        'timestamp': FieldValue.serverTimestamp(),
        'isRead': false,
      });
      print('[DriverNotificationService] ✅ Bildirim gönderildi: $receiverUserId');
    } catch (e) {
      print('[DriverNotificationService] ❌ Bildirim gönderme hatası: $e');
      rethrow;
    }
  }

  /// Yolcunun kendi bildirimlerini canlı dinlemesi
  Stream<List<DriverNotification>> getUserNotifications(String userId) {
    return _firestore
        .collection(_collectionName)
        .where('receiverUserId', isEqualTo: userId)
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => DriverNotification.fromFirestore(doc))
              .toList();
        });
  }

  /// Tümünü okundu işaretleme (batch update)
  Future<void> markNotificationsAsRead(
    String userId,
    List<String> notificationIds,
  ) async {
    if (notificationIds.isEmpty) return;

    try {
      final batch = _firestore.batch();

      for (final notificationId in notificationIds) {
        final docRef =
            _firestore.collection(_collectionName).doc(notificationId);
        batch.update(docRef, {'isRead': true});
      }

      await batch.commit();
      print('[DriverNotificationService] ✅ ${notificationIds.length} bildirim okundu işaretlendi');
    } catch (e) {
      print('[DriverNotificationService] ❌ Okundu işaretleme hatası: $e');
      rethrow;
    }
  }

  /// Tek bir bildirimi okundu işaretleme
  Future<void> markSingleNotificationAsRead(String notificationId) async {
    try {
      await _firestore
          .collection(_collectionName)
          .doc(notificationId)
          .update({'isRead': true});
      print('[DriverNotificationService] ✅ Bildirim okundu: $notificationId');
    } catch (e) {
      print('[DriverNotificationService] ❌ Okundu işaretleme hatası: $e');
    }
  }
}
