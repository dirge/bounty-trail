import 'dart:async';

import 'package:geolocator/geolocator.dart';

enum LocationAccess { granted, denied, deniedForever, serviceOff }

/// Permissions de position et flux GPS (premier plan uniquement pour l'instant).
class LocationService {
  Future<LocationAccess> ensureAccess() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    switch (perm) {
      case LocationPermission.denied:
        return LocationAccess.denied;
      case LocationPermission.deniedForever:
        return LocationAccess.deniedForever;
      default:
        return LocationAccess.granted;
    }
  }

  /// Positions du GPS, au plus une toutes les [every] (et seulement si on a bougé d'au moins 5 m).
  Stream<Position> positions({Duration every = const Duration(seconds: 10)}) {
    final raw = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
    );
    DateTime? last;
    return raw.where((p) {
      final now = DateTime.now();
      if (last != null && now.difference(last!) < every) return false;
      last = now;
      return true;
    });
  }

  Future<void> openSettings() => Geolocator.openAppSettings();
}
