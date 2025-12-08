import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

import '../../widgets/shared_map.dart';

class AdminTabRoutes extends StatefulWidget {
  const AdminTabRoutes({super.key});

  @override
  State<AdminTabRoutes> createState() => _AdminTabRoutesState();
}

class _AdminTabRoutesState extends State<AdminTabRoutes> {
  List<LatLng> _points = [];

  Future<void> _saveRoute() async {
    if (_points.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Rota boş")),
      );
      return;
    }

    await FirebaseFirestore.instance.collection("routes").add({
      "points": _points
          .map((p) => {"lat": p.latitude, "lon": p.longitude})
          .toList(),
      "createdAt": FieldValue.serverTimestamp(),
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Rota kaydedildi")),
    );

    setState(() => _points = []);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: SharedMap(
            editable: true,
            initialPoints: _points,
            onRouteSaved: (pts) => setState(() => _points = pts),
            initialPolylinePoints: [],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: ElevatedButton.icon(
            onPressed: _saveRoute,
            icon: const Icon(Icons.save),
            label: const Text("Rota Kaydet"),
          ),
        ),
      ],
    );
  }
}
