// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'dart:html' as html;

class LocationService {
  Future<Position?> getLocation() async {
    if (kIsWeb) {
      return _getLocationWeb();
    } else {
      return _getLocationMobile();
    }
  }

  // ------------------- MOBILE (Android / iOS) -------------------
  Future<Position?> _getLocationMobile() async {
    LocationPermission perm = await Geolocator.checkPermission();

    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever ||
        perm == LocationPermission.denied) {
      return null;
    }

    return await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  // ------------------- WEB (Chrome / Safari / Firefox) -------------------
  Future<Position?> _getLocationWeb() async {
    try {
      final geo = html.window.navigator.geolocation;


      final pos = await geo.getCurrentPosition();

      return Position(
        latitude: (pos.coords?.latitude ?? 0.0).toDouble(),
        longitude: (pos.coords?.longitude ?? 0.0).toDouble(),
        timestamp: DateTime.now(),
        accuracy: (pos.coords?.accuracy ?? 0.0).toDouble(),
        altitude: 0.0,
        altitudeAccuracy: 0.0,
        heading: 0.0,
        headingAccuracy: 0.0,
        speed: 0.0,
        speedAccuracy: 0.0,
      );
    } catch (e) {
      return null;
    }
  }
}
