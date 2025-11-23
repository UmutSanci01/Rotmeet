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
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  String _selectedRole = 'user';
  bool _loading = false;

  void _show(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _createAccount() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();
    if (email.isEmpty || password.isEmpty || name.isEmpty) {
      _show('Tüm alanları doldurun');
      return;
    }

    setState(() => _loading = true);
    try {
      // Write a pending user request to Firestore. A trusted admin (you) should run
      // the local `scripts/process_pending.js` script (uses Admin SDK) to create
      // the actual Auth user and set the role safely. This avoids using Cloud Functions.
      final doc = FirebaseFirestore.instance.collection('pending_users').doc();
      await doc.set({
        'email': email,
        'password': password,
        'name': name,
        'role': _selectedRole,
        'requestedBy': FirebaseAuth.instance.currentUser?.uid,
        'requestedAt': FieldValue.serverTimestamp(),
        'status': 'pending',
      });

      _show('İstek oluşturuldu (pending_users koleksiyonuna)');
      _emailController.clear();
      _passwordController.clear();
      _nameController.clear();
      setState(() => _selectedRole = 'user');
    } catch (e) {
      _show('Hata: $e');
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LoginPage()), (r) => false);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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
            TextField(controller: _passwordController, decoration: const InputDecoration(labelText: 'Şifre')),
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
