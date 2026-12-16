import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

enum LocationAccess { granted, denied, deniedForever, serviceOff }

/// Ce qu'il manque pour que le suivi continue écran verrouillé (Android).
class BackgroundStatus {
  const BackgroundStatus({required this.always, required this.notifications, required this.batteryUnrestricted});

  /// Position « Toujours autoriser ».
  final bool always;
  final bool notifications;
  final bool batteryUnrestricted;

  bool get complete => always && notifications && batteryUnrestricted;
}

/// Permissions de position et flux GPS, y compris en arrière-plan (service de premier plan Android).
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

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<BackgroundStatus> backgroundStatus() async {
    if (!_android) return const BackgroundStatus(always: true, notifications: true, batteryUnrestricted: true);
    return BackgroundStatus(
      always: await Permission.locationAlways.isGranted,
      notifications: await Permission.notification.isGranted,
      batteryUnrestricted: await Permission.ignoreBatteryOptimizations.isGranted,
    );
  }

  /// Android demande « Toujours autoriser » en deux temps : la position « pendant l'utilisation »
  /// doit déjà être accordée (voir [ensureAccess]), puis cette demande ouvre les réglages ou une boîte dédiée.
  Future<bool> requestAlways() async => (await Permission.locationAlways.request()).isGranted;

  Future<bool> requestNotifications() async => (await Permission.notification.request()).isGranted;

  Future<bool> requestBatteryExemption() async => (await Permission.ignoreBatteryOptimizations.request()).isGranted;

  /// Positions du GPS, au plus une toutes les [every] (et seulement si on a bougé d'au moins 5 m).
  /// Sur Android, un service de premier plan (notification « Partie en cours ») garde le suivi
  /// actif écran verrouillé ou appli en arrière-plan ; il s'arrête quand on annule l'abonnement.
  Stream<Position> positions({Duration every = const Duration(seconds: 10)}) {
    final LocationSettings settings = _android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 5,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Partie en cours',
              notificationText: 'Bounty Trail utilise ta position pendant la partie.',
              notificationChannelName: 'Partie en cours',
              enableWakeLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5);
    final raw = Geolocator.getPositionStream(locationSettings: settings);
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
