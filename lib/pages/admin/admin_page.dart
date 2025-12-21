import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../login_page.dart';
import 'admin_tab_users.dart';
import 'admin_tab_routes.dart';
import 'admin_map_controller.dart';
import '../../widgets/shared_map.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});

  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage>
    with SingleTickerProviderStateMixin {

  late TabController _tabController;
  final AdminMapController _mapParamsController = AdminMapController();
  final GlobalKey<SharedMapState> _mapKey = GlobalKey<SharedMapState>();

  // Map State
  List<LatLng> _markers = [];
  List<LatLng> _polyline = [];
  List<String> _pointLabels = [];
  Function(LatLng)? _onMapTap;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    
    // Wire up the controller methods
    _mapParamsController.setMarkers = (markers) {
      if (mounted) setState(() => _markers = markers);
    };
    _mapParamsController.setPolyline = (polyline) {
      if (mounted) setState(() => _polyline = polyline);
    };
    _mapParamsController.setOnTap = (callback) {
      if (mounted) setState(() => _onMapTap = callback);
    };
    _mapParamsController.calculateRoute = () async {
      await _mapKey.currentState?.calculateRoute();
    };
    _mapParamsController.getRoutePolyline = () {
      return _mapKey.currentState?.routePoints ?? [];
    };
    _mapParamsController.setPointLabels = (labels) {
      if (mounted) setState(() => _pointLabels = labels);
    };
    _mapParamsController.fitBounds = (points) {
      _mapKey.currentState?.fitBounds(points);
    };
  }
  
  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Admin Paneli"),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.person_add), text: "Kullanıcı İşlemleri"),
            Tab(icon: Icon(Icons.alt_route), text: "Güzergâh İşlemleri"),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await FirebaseAuth.instance.signOut();
              if (!mounted) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const LoginPage()),
              );
            },
          )
        ],
      ),
      body: Column(
        children: [
          // 1. Shared Map (Always Visible)
          SizedBox(
            height: 300,
            child: SharedMap(
              key: _mapKey,
              editable: true,
              initialCenter: const LatLng(41.0082, 28.9784),
              showControls: false,
              initialPoints: _markers,
              initialPolylinePoints: _polyline,
              pointLabels: _pointLabels,
              autoCenter: false, // Don't auto-move on update. Let controller do explicit fits.
              onTap: _onMapTap,
            ),
          ),
          
          // 2. Tab Content (Options Only)
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                AdminTabUsers(
                  mapController: _mapParamsController, 
                  tabController: _tabController,
                  tabIndex: 0,
                ),
                AdminTabRoutes(
                  mapController: _mapParamsController,
                  tabController: _tabController,
                  tabIndex: 1,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

