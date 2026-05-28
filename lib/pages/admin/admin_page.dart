import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:latlong2/latlong.dart';

import '../login_page.dart';
import 'admin_tab_users.dart';
import 'admin_tab_routes.dart';
import 'admin_tab_stations.dart';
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
  List<List<LatLng>> _routeSegments = [];
  List<String> _pointLabels = [];
  // Meeting points and walking lines (rendered separately)
  List<LatLng> _meetingPointMarkers = [];
  List<List<LatLng>> _walkingLines = [];

  Function(LatLng)? _onMapTap;
  bool _autoCalculateRoute = true;
  Function(int, LatLng)? _onMarkerTap;
  LatLng? _selectedMarker;
  Widget? _mapOverlay; // kept for non-routes tabs

  // Notifiers owned by admin_tab_routes, stored here so SharedMap can subscribe once.
  ValueNotifier<double>? _pullNotifier;
  ValueNotifier<String>? _statsNotifier;
  Future<void> Function()? _calculateRouting;
  Future<void> Function()? _saveRoute;
  bool Function()? _isCalculating;
  bool Function()? _hasPoints;
  String? Function()? _editingRouteId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    
    // Wire up the controller methods
    _mapParamsController.setPullNotifier = (n) {
      if (mounted) setState(() => _pullNotifier = n);
    };
    _mapParamsController.setStatsNotifier = (n) {
      if (mounted) setState(() => _statsNotifier = n);
    };
    _mapParamsController.setCalculateRouting = (fn) {
      if (mounted) setState(() => _calculateRouting = fn);
    };
    _mapParamsController.setSaveRoute = (fn) {
      if (mounted) setState(() => _saveRoute = fn);
    };
    _mapParamsController.setIsCalculating = (g) {
      if (mounted) setState(() => _isCalculating = g);
    };
    _mapParamsController.setHasPoints = (g) {
      if (mounted) setState(() => _hasPoints = g);
    };
    _mapParamsController.setEditingRouteId = (g) {
      if (mounted) setState(() => _editingRouteId = g);
    };
    _mapParamsController.setMapOverlay = (overlay) {
      if (mounted) setState(() => _mapOverlay = overlay);
    };
    _mapParamsController.setMarkers = (markers) {
      if (mounted) setState(() => _markers = markers);
    };
    _mapParamsController.setPolyline = (polyline) {
      if (mounted) setState(() => _polyline = polyline);
    };
    _mapParamsController.setRouteSegments = (segments) {
      if (mounted) setState(() => _routeSegments = segments);
    };
    _mapParamsController.setMeetingPoints = (meetingPoints) {
      if (mounted) setState(() => _meetingPointMarkers = meetingPoints);
    };
    _mapParamsController.setWalkingLines = (lines) {
      if (mounted) setState(() => _walkingLines = lines);
    };
    _mapParamsController.setOnTap = (callback) {
      if (mounted) setState(() => _onMapTap = callback);
    };
    _mapParamsController.calculateRoute = () async {
      await _mapKey.currentState?.calculateRoute(isManual: true);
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
    _mapParamsController.setAutoCalculateRoute = (val) {
      if (mounted) setState(() => _autoCalculateRoute = val);
    };
    _mapParamsController.setOnMarkerTap = (callback) {
      if (mounted) setState(() => _onMarkerTap = callback);
    };
    _mapParamsController.setSelectedMarker = (marker) {
      if (mounted) setState(() => _selectedMarker = marker);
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
            Tab(icon: Icon(Icons.store), text: "İstasyon İşlemleri"),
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
              routeSegments: _routeSegments,
              meetingPoints: _meetingPointMarkers,
              walkingLines: _walkingLines,
              pointLabels: _pointLabels,
              mapOverlay: _mapOverlay,
              pullNotifier: _pullNotifier,
              statsNotifier: _statsNotifier,
              onCalculateRouting: _calculateRouting,
              onSaveRoute: _saveRoute,
              isCalculatingGetter: _isCalculating,
              hasPointsGetter: _hasPoints,
              editingRouteIdGetter: _editingRouteId,

              autoCenter: false, // Don't auto-move on update. Let controller do explicit fits.
              onTap: _onMapTap,
              autoCalculateRoute: _autoCalculateRoute,
              onMarkerTap: _onMarkerTap,
              selectedMarker: _selectedMarker,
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
                AdminTabStations(
                  mapController: _mapParamsController,
                  tabController: _tabController,
                  tabIndex: 1,
                ),
                AdminTabRoutes(
                  mapController: _mapParamsController,
                  tabController: _tabController,
                  tabIndex: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

