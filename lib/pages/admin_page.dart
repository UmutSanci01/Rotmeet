import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'login_page.dart';
import '../widgets/shared_map.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  final _emailController = TextEditingController();
  final _nameController = TextEditingController();
  String _selectedRole = 'user';
  bool _loading = false;

  void _show(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _createAccount() async {
    final email = _emailController.text.trim();
    final name = _nameController.text.trim();
    if (email.isEmpty || name.isEmpty) {
      _show('Email ve İsim gerekli');
      return;
    }

    setState(() => _loading = true);
    try {
      // Generate a temporary password for the new user (not stored in Firestore).
      // User will need to reset password to set their own secure password.
      final tempPassword = _generateTempPassword();
      
      // Create Auth user (password is handled securely by Firebase Auth).
      final userCred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: tempPassword,
      );
      final uid = userCred.user!.uid;

      // Write only metadata to Firestore (NO password stored).
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'name': name,
        'role': _selectedRole,
        'email': email,
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Send password reset email so user can set their own password.
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);

      _show('Kullanıcı oluşturuldu. Şifre sıfırlama e-postası gönderildi.');
      _emailController.clear();
      _nameController.clear();
      setState(() => _selectedRole = 'user');
    } on FirebaseAuthException catch (e) {
      _show('Auth hatası: ${e.message}');
    } catch (e) {
      _show('Hata: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  String _generateTempPassword() {
    // Generate a temporary random password (user will reset it).
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!@#\$%';
    return List.generate(16, (i) => chars[DateTime.now().microsecond % chars.length]).join();
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginPage()), (r) => false);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Yönetici Sayfası'), actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _signOut)]),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SharedMap(editable: true),
            const Text('Yeni Hesap Oluştur', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            TextField(controller: _emailController, decoration: const InputDecoration(labelText: 'Email')),
            const SizedBox(height: 8),
            TextField(controller: _nameController, decoration: const InputDecoration(labelText: 'İsim')),
            const SizedBox(height: 8),
            DropdownButton<String>(value: _selectedRole, items: const [
              DropdownMenuItem(value: 'user', child: Text('User')),
              DropdownMenuItem(value: 'driver', child: Text('Driver')),
              DropdownMenuItem(value: 'admin', child: Text('Admin')),
            ], onChanged: (v) => setState(() => _selectedRole = v ?? 'user')),
            const SizedBox(height: 16),
            _loading ? const CircularProgressIndicator() : ElevatedButton(onPressed: _createAccount, child: const Text('Hesap Oluştur')),
          ],
        ),
      ),
    );
  }
}
