import 'package:cloud_firestore/cloud_firestore.dart';

class PassengerProfile {
  final String uid;
  final String name;
  final String role;
  final List<String> routeIds;

  const PassengerProfile({
    required this.uid,
    required this.name,
    required this.role,
    required this.routeIds,
  });

  factory PassengerProfile.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? <String, dynamic>{};
    return PassengerProfile(
      uid: doc.id,
      name: (data['name'] ?? 'Yolcu').toString(),
      role: (data['role'] ?? 'user').toString(),
      routeIds: (data['routeIds'] as List? ?? [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}
