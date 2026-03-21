import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AdminTabOrganizations extends StatefulWidget {
  const AdminTabOrganizations({super.key});

  @override
  State<AdminTabOrganizations> createState() => _AdminTabOrganizationsState();
}

class _AdminTabOrganizationsState extends State<AdminTabOrganizations> {
  final _nameController = TextEditingController();
  bool _loading = false;

  Future<void> _createOrganization() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Lütfen kurum adı girin")),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      // Create a new org document
      // We can let Firestore generate the ID, or create a slug. 
      // Firestore auto-id is safer for collision.
      final docRef = await FirebaseFirestore.instance.collection('organizations').add({
        'name': name,
        'createdAt': FieldValue.serverTimestamp(),
      });

      if (mounted) {
        _nameController.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Kurum oluşturuldu! ID: ${docRef.id}")),
        );
        Navigator.pop(context); // Close dialog
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Hata: $e")),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showCreateDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Yeni Kurum (Müşteri) Ekle"),
        content: TextField(
          controller: _nameController,
          decoration: const InputDecoration(
            labelText: "Kurum Adı",
            hintText: "Örn: B Koleji",
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("İptal"),
          ),
          ElevatedButton(
            onPressed: _loading ? null : _createOrganization,
            child: _loading 
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) 
              : const Text("Oluştur"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('organizations')
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          // 1. Hata kontrolü
          if (snapshot.hasError) {
            return Center(
              child: SelectableText(
                "Firebase Hatası: ${snapshot.error}",
                style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
              ),
            );
          }

          // 2. Bağlantı/yükleme durumu kontrolü
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          // 3. Veri boş mu kontrolü
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(child: Text("Henüz kayıtlı veri bulunmuyor."));
          }

          // 4. Başarıyla geçen durumlarda render et
          final docs = snapshot.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final id = docs[index].id;
              final name = data['name'] ?? 'İsimsiz Kurum';
              
              // Special case for default org
              final isDefault = id == 'org_default_001';

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: isDefault ? Colors.blue : Colors.purple,
                    child: Icon(isDefault ? Icons.star : Icons.business, color: Colors.white),
                  ),
                  title: Text(name, style: TextStyle(fontWeight: isDefault ? FontWeight.bold : FontWeight.normal)),
                  subtitle: Text("ID: $id"),
                  trailing: IconButton(
                    icon: const Icon(Icons.copy, size: 20),
                    onPressed: () {
                      // Copy ID to clipboard logic could go here
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("ID: $id")));
                    },
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showCreateDialog,
        backgroundColor: Colors.purple,
        child: const Icon(Icons.add),
      ),
    );
  }
}
