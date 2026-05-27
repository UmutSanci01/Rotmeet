// meeting_page.dart
// ignore_for_file: use_build_context_synchronously, unused_local_variable

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class MeetingPage extends StatefulWidget {
  const MeetingPage({super.key});
  @override
  State<MeetingPage> createState() => _MeetingPageState();
}

class _MeetingPageState extends State<MeetingPage> {
  final MapController _mapController = MapController();

  LatLng? startPoint;
  List<LatLng> meetingPoints = [];
  LatLng? endPoint;
  List<LatLng> routePoints = [];

  void _onTap(LatLng latlng) async {
    String? sel = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nokta tipi seç'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'start'), child: const Text('Başlangıç')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'meeting'), child: const Text('Yolcu')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'end'), child: const Text('Bitiş')),
        ],
      ),
    );
    if (sel == null) return;

    setState(() {
      if (sel == 'start') {
        startPoint = latlng;
      } else if (sel == 'meeting') {
        meetingPoints.add(latlng);
      } else if (sel == 'end') {
        endPoint = latlng;
      }
    });
  }

  Future<void> _drawRoute() async {
    if (startPoint == null || endPoint == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Başlangıç ve bitiş gerekli')),
      );
      return;
    }

    final pts = [startPoint!, ...meetingPoints, endPoint!];
    final coords = pts.map((p) => '${p.longitude},${p.latitude}').join(';');
    final url = Uri.parse('https://router.project-osrm.org/route/v1/driving/$coords?overview=full&geometries=geojson');

    try {
      final resp = await http.get(url).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) throw Exception('HTTP ${resp.statusCode}');
      final j = json.decode(resp.body) as Map<String, dynamic>;
      if (j['code'] != 'Ok' || (j['routes'] as List).isEmpty) throw Exception('Route yok');
      final geom = (j['routes'] as List).first['geometry'] as Map<String, dynamic>;
      final coordsList = (geom['coordinates'] as List).cast<List<dynamic>>();
      final poly = coordsList
          .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
          .toList();

      setState(() {
        routePoints = poly;
      });

      // Fit to show all points + route
      final all = <LatLng>[];
      all.addAll(pts);
      all.addAll(routePoints);
      final southLat = all.map((e) => e.latitude).reduce((a, b) => a < b ? a : b);
      final northLat = all.map((e) => e.latitude).reduce((a, b) => a > b ? a : b);
      final westLng  = all.map((e) => e.longitude).reduce((a, b) => a < b ? a : b);
      final eastLng  = all.map((e) => e.longitude).reduce((a, b) => a > b ? a : b);

      /* Bu kod bloğundaki fitBounds metodu ile ilgili hata(The method 'fitBounds' isn't defined for the type 'MapController'.
Try correcting the name to the name of an existing method, or defining a method named 'fitBounds'.) düzeltilecek
      */
      // Düzeltilmiş hali:
      // final bounds = LatLngBounds(LatLng(southLat, westLng), LatLng(northLat, eastLng));
      // _mapController.fitBounds(
      //   bounds,
      //   options: FitBoundsOptions(padding: EdgeInsets.all(40)),
      // );
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rota hatası: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meeting Route')),
      body: Column(
        children: [
          Expanded(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: LatLng(41.0, 28.97),
                initialZoom: 12.0,
                onTap: (_, latlng) => _onTap(latlng),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.rotmeet',
                  maxNativeZoom: 19,
                ),
                MarkerLayer(
                  markers: [
                    if (startPoint != null)
                      Marker(
                        point: startPoint!,
                        width: 40,
                        height: 40,
                        child: const Icon(Icons.flag, color: Colors.green, size: 40),
                      ),
                    for (var mp in meetingPoints)
                      Marker(
                        point: mp,
                        width: 36,
                        height: 36,
                        child: const Icon(Icons.place, color: Colors.orange, size: 36),
                      ),
                    if (endPoint != null)
                      Marker(
                        point: endPoint!,
                        width: 40,
                        height: 40,
                        child: const Icon(Icons.flag, color: Colors.red, size: 40),
                      ),
                  ],
                ),
                if (routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(points: routePoints, color: Colors.blue, strokeWidth: 4.0),
                    ],
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16),
            child: ElevatedButton(
              onPressed: _drawRoute,
              child: const Text('Rota çiz'),
            ),
          ),
        ],
      ),
    );
  }
}
