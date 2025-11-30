import 'package:flutter/material.dart';
import '../widgets/shared_map.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'login_page.dart';

class DriverPage extends StatefulWidget {
  const DriverPage({super.key});

  @override
  State<DriverPage> createState() => _DriverPageState();
}

class _DriverPageState extends State<DriverPage> {
  String _routeStatus = 'idle'; // idle, enRoute, stopped, arrived
  String? _currentRouteId;

  Future<void> _signOut(BuildContext context) async {
    await FirebaseAuth.instance.signOut();
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginPage()),
      (r) => false,
    );
  }

  Future<void> _updateRouteStatus(String status) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() => _routeStatus = status);
    try {
      await FirebaseFirestore.instance.collection('users').doc(user.uid).update(
        {'routeStatus': status},
      );
    } catch (_) {
      // If update fails (doc may not exist), try set with merge
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'routeStatus': status,
      }, SetOptions(merge: true));
    }
  }

  void _startRoute() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    // create a new route document
    final routesRef = FirebaseFirestore.instance.collection('routes');
    final now = Timestamp.now();
    try {
      final docRef = await routesRef.add({
        'driverId': user.uid,
        'status': 'enRoute',
        'startedAt': now,
      });
      _currentRouteId = docRef.id;
    } catch (e) {
      // ignore create errors, still update user status
      _currentRouteId = null;
    }
    await _updateRouteStatus('enRoute');
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Rota başlatıldı')));
  }

  void _stopRoute() async {
    final now = Timestamp.now();
    if (_currentRouteId != null) {
      try {
        await FirebaseFirestore.instance
            .collection('routes')
            .doc(_currentRouteId)
            .update({'status': 'stopped', 'stoppedAt': now});
      } catch (e) {
        // ignore
      }
    }
    await _updateRouteStatus('stopped');
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Rota duraklatıldı')));
  }

  void _arriveAndFinish() async {
    // Confirm before finishing
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rota tamamlansın mı?'),
        content: const Text(
          'Varışta rotayı bitirmek istediğinize emin misiniz?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('İptal'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Evet'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final now = Timestamp.now();
    if (_currentRouteId != null) {
      try {
        await FirebaseFirestore.instance
            .collection('routes')
            .doc(_currentRouteId)
            .update({'status': 'arrived', 'arrivedAt': now, 'finishedAt': now});
      } catch (e) {
        // ignore
      }
    }
    await _updateRouteStatus('arrived');
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Varış: rota tamamlandı')));
  }

  Color _statusColor() {
    switch (_routeStatus) {
      case 'enRoute':
        return Colors.green;
      case 'stopped':
        return Colors.orange;
      case 'arrived':
        return Colors.blueGrey;
      default:
        return Colors.grey.shade400;
    }
  }

  String _statusText() {
    switch (_routeStatus) {
      case 'enRoute':
        return 'Rota: Başladı';
      case 'stopped':
        return 'Rota: Durduruldu';
      case 'arrived':
        return 'Rota: Varışta';
      default:
        return 'Rota: Hazır';
    }
  }

  @override
  void initState() {
    super.initState();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      // try to find an active route (not finished)
      FirebaseFirestore.instance
          .collection('routes')
          .where('driverId', isEqualTo: user.uid)
          .where('finishedAt', isNull: true)
          .orderBy('startedAt', descending: true)
          .limit(1)
          .get()
          .then((snap) {
            if (snap.docs.isNotEmpty) {
              final doc = snap.docs.first;
              final data = doc.data();
              if (mounted) {
                setState(() {
                  _currentRouteId = doc.id;
                  _routeStatus = (data['status'] ?? _routeStatus) as String;
                });
              }
            }
          })
          .catchError((_) {});
    }
  }

  String _formatTimestamp(dynamic t) {
    if (t == null) return '-';
    try {
      Timestamp ts = t as Timestamp;
      final dt = ts.toDate();
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return t.toString();
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sürücü Paneli'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => _signOut(context),
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF00C6FF), Color(0xFF0072FF)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Column(
          children: [
            Expanded(flex: 3, child: SharedMap()),
            Expanded(
              flex: 2,
              child: FutureBuilder<DocumentSnapshot>(
                future: FirebaseFirestore.instance
                    .collection('users')
                    .doc(user!.uid)
                    .get(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return const Center(child: CircularProgressIndicator());
                  if (!snapshot.hasData || !snapshot.data!.exists)
                    return const Center(
                      child: Text('Kullanıcı verisi bulunamadı.'),
                    );
                  final data = snapshot.data!.data() as Map<String, dynamic>;
                  final name = data['name'] ?? '';
                  final role = data['role'] ?? 'driver';
                  final existingStatus = data['routeStatus'] as String?;
                  if (existingStatus != null &&
                      existingStatus != _routeStatus) {
                    // Sync initial status from Firestore
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted)
                        setState(() => _routeStatus = existingStatus);
                    });
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 12.0,
                    ),
                    child: Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 6,
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'İsim: $name',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Rol: $role',
                                      style: const TextStyle(
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                                Row(
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        color: _statusColor(),
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      _statusText(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (_currentRouteId != null)
                                      FutureBuilder<DocumentSnapshot>(
                                        future: FirebaseFirestore.instance
                                            .collection('routes')
                                            .doc(_currentRouteId)
                                            .get(),
                                        builder: (context, rsnap) {
                                          if (rsnap.connectionState ==
                                              ConnectionState.waiting)
                                            return const SizedBox(
                                              height: 24,
                                              child: Center(
                                                child: SizedBox(
                                                  width: 16,
                                                  height: 16,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                ),
                                              ),
                                            );
                                          if (!rsnap.hasData ||
                                              !rsnap.data!.exists)
                                            return const Text(
                                              'Aktif rota bilgisi yok.',
                                            );
                                          final rdata =
                                              rsnap.data!.data()
                                                  as Map<String, dynamic>;
                                          final started = rdata['startedAt'];
                                          final stopped = rdata['stoppedAt'];
                                          final arrived = rdata['arrivedAt'];
                                          return Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  const Text(
                                                    'Aktif Rota: ',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                  Expanded(
                                                    child: Text(
                                                      _currentRouteId ?? '-',
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    icon: const Icon(
                                                      Icons.copy,
                                                      size: 16,
                                                    ),
                                                    constraints:
                                                        const BoxConstraints(),
                                                    padding: EdgeInsets.zero,
                                                    onPressed: () {
                                                      Clipboard.setData(
                                                        ClipboardData(
                                                          text:
                                                              _currentRouteId ??
                                                              '',
                                                        ),
                                                      );
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            'Rota id kopyalandı',
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                'Başlama: ${_formatTimestamp(started)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                              Text(
                                                'Durdurma: ${_formatTimestamp(stopped)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                              Text(
                                                'Varış: ${_formatTimestamp(arrived)}',
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      )
                                    else
                                      const Text(
                                        'Aktif rota yok.',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed: (_routeStatus == 'enRoute')
                                        ? null
                                        : _startRoute,
                                    icon: const Icon(Icons.play_arrow),
                                    label: const Text('Rota Başlat'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.green,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed:
                                        (_routeStatus == 'idle' ||
                                            _routeStatus == 'arrived')
                                        ? null
                                        : _stopRoute,
                                    icon: const Icon(Icons.pause),
                                    label: const Text('Durdur'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.orange,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: ElevatedButton.icon(
                                    onPressed:
                                        (_routeStatus == 'enRoute' ||
                                            _routeStatus == 'stopped')
                                        ? _arriveAndFinish
                                        : null,
                                    icon: const Icon(Icons.flag),
                                    label: const Text('Varışta Bitir'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.blue,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
