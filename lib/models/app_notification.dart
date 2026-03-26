import 'package:cloud_firestore/cloud_firestore.dart';

class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.message,
    required this.type,
    required this.read,
    required this.createdAt,
    this.routeId,
    this.stopName,
  });

  final String id;
  final String userId;
  final String title;
  final String message;
  final String type; // 'my_stop_arrived' | 'factory_arrived' | 'route_started'
  final bool read;
  final DateTime? createdAt;
  final String? routeId;
  final String? stopName;

  factory AppNotification.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};
    final ts = data['createdAt'];

    return AppNotification(
      id: doc.id,
      userId: (data['userId'] ?? '').toString(),
      title: (data['title'] ?? 'Bildirim').toString(),
      message: (data['message'] ?? '').toString(),
      type: (data['type'] ?? '').toString(),
      read: data['read'] == true,
      createdAt: ts is Timestamp ? ts.toDate() : null,
      routeId: data['routeId']?.toString(),
      stopName: data['stopName']?.toString(),
    );
  }
}
