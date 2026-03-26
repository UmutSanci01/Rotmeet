import 'package:cloud_firestore/cloud_firestore.dart';

class DriverNotification {
  const DriverNotification({
    required this.id,
    required this.receiverUserId,
    required this.message,
    required this.timestamp,
    required this.isRead,
  });

  final String id;
  final String receiverUserId;
  final String message;
  final DateTime timestamp;
  final bool isRead;

  factory DriverNotification.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    final ts = data['timestamp'] as Timestamp?;

    return DriverNotification(
      id: doc.id,
      receiverUserId: (data['receiverUserId'] ?? '').toString(),
      message: (data['message'] ?? '').toString(),
      timestamp: ts?.toDate() ?? DateTime.now(),
      isRead: data['isRead'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'receiverUserId': receiverUserId,
      'message': message,
      'timestamp': Timestamp.fromDate(timestamp),
      'isRead': isRead,
    };
  }
}
