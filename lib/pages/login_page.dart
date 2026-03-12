import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'admin/admin_page.dart';
import 'user_page.dart';
import 'driver_page.dart';
import 'parent_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;

  void _show(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _signIn() async {
    setState(() => _loading = true);
    try {
      var email = _emailController.text.trim();
      final password = _passwordController.text;
      if (email.isEmpty || password.isEmpty) {
        _show('Email/Kullanıcı Adı ve şifre gerekli');
        setState(() => _loading = false);
        return;
      }

      // If input is not an email, assume it's a student username
      if (!email.contains('@')) {
        email = "$email@student.rotmeet.com";
      }

      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final uid = cred.user!.uid;

      // First check custom claims from ID token (server-side source of truth for admin)
      final idTokenResult = await cred.user!.getIdTokenResult(true);
      final claims = idTokenResult.claims;
      final isAdmin = claims != null && claims['admin'] == true;
      if (isAdmin) {
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const AdminPage()));
        return;
      }

      // Fallback: read role from Firestore for non-admin roles
      final docRef = FirebaseFirestore.instance.collection('users').doc(uid);
      final snap = await docRef.get();
      String role = 'user';
      if (!snap.exists) {
        // Create default user doc (role=user)
        await docRef.set({'name': cred.user!.displayName ?? '', 'role': role});
      } else {
        final data = snap.data() as Map<String, dynamic>;
        role = (data['role'] ?? 'user') as String;
      }

      if (role == 'admin') {
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const AdminPage()));
      } else if (role == 'driver') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DriverPage()),
        );
      } else if (role == 'parent') {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const ParentPage()),
        );
      } else {
        Navigator.of(
          context,
        ).pushReplacement(MaterialPageRoute(builder: (_) => const UserPage()));
      }
    } on FirebaseAuthException catch (e) {
      _show(e.message ?? 'Giriş hatası');
    } catch (e) {
      _show('Hata: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF6A11CB), Color(0xFF2575FC)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline, size: 72, color: Colors.white),
                const SizedBox(height: 16),
                const Text(
                  'Hoşgeldiniz',
                  style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 32),
                Card(
                  elevation: 8,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  color: Colors.white.withOpacity(0.95),
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Column(
                      children: [
                        TextField(
                          controller: _emailController,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.email_outlined),
                            labelText: 'Email veya Kullanıcı Adı',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _signIn(),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _passwordController,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.lock_outline),
                            labelText: 'Şifre',
                            border: OutlineInputBorder(),
                          ),
                          obscureText: true,
                          onSubmitted: (_) => _signIn(),
                        ),
                        const SizedBox(height: 24),
                        _loading
                            ? const CircularProgressIndicator()
                            : SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: ElevatedButton(
                                  onPressed: _signIn,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF2575FC),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    elevation: 4,
                                  ),
                                  child: const Text(
                                    'Giriş Yap',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                        ElevatedButton(onPressed: eskiRotalariZimmetle, child: Text("Migrate"))
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}



Future<void> eskiRotalariZimmetle() async {
  try {
    final firestore = FirebaseFirestore.instance;
    final aktifAdminUid = FirebaseAuth.instance.currentUser?.uid;

    if (aktifAdminUid == null) {
      print('Hata: Giriş yapmış bir admin yok.');
      return;
    }

    // 1. Tüm rotaları çekiyoruz (Filtresiz, çünkü eksik alanı filtreleyemeyiz)
    final snapshot = await firestore.collection('station_locations').get();
    
    int guncellenenSayisi = 0;

    // 2. Her bir rotayı tek tek kontrol ediyoruz
    for (var doc in snapshot.docs) {
      final data = doc.data();
      
      // Eğer 'owner_id' alanı belgede HİÇ YOKSA:
      if (!data.containsKey('owner_id')) {
        // Belgeyi güncelle ve sahibini aktif admin yap
        await doc.reference.update({
          'owner_id': aktifAdminUid,
        });
        guncellenenSayisi++;
      }
    }

    print('Operasyon Tamamlandı: $guncellenenSayisi adet eski rota güncellendi.');
    
  } catch (e) {
    print('Zimmetleme sırasında hata oluştu: $e');
  }
}