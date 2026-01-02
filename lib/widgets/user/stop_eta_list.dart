import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../utils/rta_calculator.dart';

class StopEtaList extends StatelessWidget {
  final List<dynamic> stopsList;
  final LatLng? currentVehiclePos;

  const StopEtaList({
    super.key,
    required this.stopsList,
    required this.currentVehiclePos,
  });

  @override
  Widget build(BuildContext context) {
    if (currentVehiclePos == null || stopsList.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Text(
          'Durak bilgileri bulunamadı',
          style: TextStyle(color: Colors.grey[600], fontSize: 12),
        ),
      );
    }

    // Build widgets directly
    final stopWidgets = <Widget>[];
    const averageSpeed = 60.0; // 60 km/h

    for (int i = 0; i < stopsList.length; i++) {
      try {
        final stop = stopsList[i];
        if (stop is! Map<String, dynamic>) continue;

        final stopName = stop['name'] ?? 'Durak ${i + 1}';
        late LatLng stopLocation;
        final pos = stop['position'];
        
        if (pos != null && pos is GeoPoint) {
          stopLocation = LatLng(pos.latitude, pos.longitude);
        } else {
          final lat = stop['lat'];
          final lon = stop['lon'];
          if (lat != null && lon != null) {
            stopLocation = LatLng(
              (lat as num).toDouble(),
              (lon as num).toDouble(),
            );
          } else {
            continue;
          }
        }

        final distanceKm = RTACalculator.haversineDistance(
          currentVehiclePos!,
          stopLocation,
        );
        final minutes = distanceKm / averageSpeed * 60.0;
        final arrivalTime = DateTime.now().add(
          Duration(minutes: minutes.toInt()),
        );
        final arrivalTimeStr =
            '${arrivalTime.hour.toString().padLeft(2, '0')}:${arrivalTime.minute.toString().padLeft(2, '0')}';

        stopWidgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6.0),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: Colors.blue.shade300, width: 3),
                ),
                color: Colors.grey.shade50,
              ),
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                   Text(
                    stopName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${distanceKm.toStringAsFixed(2)} km',
                        style: TextStyle(fontSize: 11, color: Colors.grey[700]),
                      ),
                      Text(
                        '${minutes.toStringAsFixed(0)} dk',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      ),
                      Text(
                        arrivalTimeStr,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      } catch (e) {
        // Skip invalid
      }
    }

    if (stopWidgets.isEmpty) {
       return Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Text(
          'Durak bilgileri hesaplanamadı',
          style: TextStyle(color: Colors.grey[600], fontSize: 12),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Duraklar ve ETA',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        ...stopWidgets,
      ],
    );
  }
}
