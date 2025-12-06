import 'package:flutter/material.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'login_page.dart';
import 'loc.dart';
import 'package:geolocator/geolocator.dart';

class UserPage extends StatelessWidget {
  const UserPage({super.key});

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginPage()), (r) => false);
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
     return Scaffold(
       appBar: AppBar(title: const Text('Kullanıcı Sayfası'), actions: [IconButton(icon: const Icon(Icons.logout), onPressed: () => _signOut(context))]),
       body: Column(
         children: [
           SharedMap(),
           Expanded(
             child: FutureBuilder<DocumentSnapshot>(
               future: FirebaseFirestore.instance.collection('users').doc(user!.uid).get(),
               builder: (context, snapshot) {
                 if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
                 if (!snapshot.hasData || !snapshot.data!.exists) return const Center(child: Text('Kullanıcı verisi bulunamadı.'));
                 final data = snapshot.data!.data() as Map<String, dynamic>;
                 final name = data['name'] ?? '';
                 final role = data['role'] ?? 'user';
                 return Padding(
                   padding: const EdgeInsets.all(16.0),
                   child: Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     children: [
                       Text('İsim: $name'),
                       const SizedBox(height: 8),
                       Text('Rol: $role'),
                       // Text for location using loc.dart
                       FutureBuilder(
                        future: Geolocator.checkPermission(),
                        builder: (_, snap) {
                          return Text("Perm: ${snap.data}");
                        },
                      ),
                       FutureBuilder(
                         future: LocationService().getLocation(),
                         builder: (context, locSnapshot) {
                           if (locSnapshot.connectionState == ConnectionState.waiting) {
                             return const Text('Konum yükleniyor...');
                           }
                           if (!locSnapshot.hasData || locSnapshot.data == null) {
                             return const Text('Konum alınamadı.');
                           }
                           final position = locSnapshot.data!;
                           return Text('Konum: Lat ${position.latitude}, Lon ${position.longitude}');
                         },
                       ),
                     ],
                   ),
                 );
               },
             ),
           ),
         ],
       ),
     );
  }
}
