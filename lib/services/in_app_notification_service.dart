import 'package:cloud_firestore/cloud_firestore.dart';

class InAppNotificationService {
  InAppNotificationService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Stream<QuerySnapshot<Map<String, dynamic>>> watchUnread(String userId) {
    return _firestore
        .collection('notifications')
        .where('userId', isEqualTo: userId)
        .where('read', isEqualTo: false)
        .snapshots();
  }

  Future<void> markRead(String docId) {
    return _firestore.collection('notifications').doc(docId).update({
      'read': true,
    });
  }
}
