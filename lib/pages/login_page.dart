import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'admin_page.dart';
import 'user_page.dart';
import 'driver_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _loading = false;

  void _show(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _signIn() async {
    setState(() => _loading = true);
    try {
      final email = _emailController.text.trim();
      final password = _passwordController.text;
      if (email.isEmpty || password.isEmpty) {
        _show('Email ve şifre gerekli');
        setState(() => _loading = false);
        return;
      }

      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(email: email, password: password);
      final uid = cred.user!.uid;

      // First check custom claims from ID token (server-side source of truth for admin)
      final idTokenResult = await cred.user!.getIdTokenResult(true);
      final claims = idTokenResult.claims;
      final isAdmin = claims != null && claims['admin'] == true;
      if (isAdmin) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AdminPage()));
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
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const AdminPage()));
      } else if (role == 'driver') {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const DriverPage()));
      } else {
        Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const UserPage()));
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
      appBar: AppBar(title: const Text('Giriş')),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(controller: _emailController, decoration: const InputDecoration(labelText: 'Email')),
            const SizedBox(height: 8),
            TextField(controller: _passwordController, decoration: const InputDecoration(labelText: 'Şifre'), obscureText: true),
            const SizedBox(height: 16),
            _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _signIn, child: const Text('Giriş Yap')),
          ],
        ),
      ),
    );
  }
}
