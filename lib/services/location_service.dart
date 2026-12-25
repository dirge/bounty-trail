import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

enum LocationAccess {
  granted,
  denied,
  deniedForever,
  serviceOff;

  String get message => switch (this) {
        granted => 'GPS prêt.',
        serviceOff => 'Active la localisation du téléphone pour jouer.',
        denied || deniedForever => 'La position est indispensable pour jouer.',
      };

  String get actionLabel => switch (this) {
        serviceOff => 'Activer la localisation',
        deniedForever => 'Ouvrir les réglages',
        _ => 'Autoriser la position',
      };
}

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
  /// Vérifie l'accès en demandant la permission si besoin.
  Future<LocationAccess> ensureAccess() => _access(ask: true);

  /// Vérifie l'accès sans rien demander au joueur (contrôle régulier).
  Future<LocationAccess> checkAccess() => _access(ask: false);

  Future<LocationAccess> _access({required bool ask}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    var perm = await Geolocator.checkPermission();
    if (ask && perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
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

  /// Ma position, une seule fois (salle d'attente), sans lancer le suivi en arrière-plan.
  Future<Position> current() => Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );

  /// Positions du GPS, environ une toutes les [every]. Sur Android, même immobile : c'est le système
  /// qui réveille l'appli, plus fiable écran verrouillé que nos propres minuteries.
  /// Sur Android, un service de premier plan (notification « Partie en cours ») garde le suivi
  /// actif écran verrouillé ou appli en arrière-plan ; il s'arrête quand on annule l'abonnement.
  Stream<Position> positions({Duration every = const Duration(seconds: 10)}) {
    final LocationSettings settings = _android
        ? AndroidSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 0,
            intervalDuration: every,
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Partie en cours',
              notificationText: 'Bounty Trail utilise ta position pendant la partie.',
              notificationChannelName: 'Partie en cours',
              enableWakeLock: true,
              enableWifiLock: true,
              setOngoing: true,
            ),
          )
        : const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5);
    final raw = Geolocator.getPositionStream(locationSettings: settings);
    if (_android) return raw; // cadence déjà réglée par intervalDuration
    DateTime? last;
    return raw.where((p) {
      final now = DateTime.now();
      if (last != null && now.difference(last!) < every) return false;
      last = now;
      return true;
    });
  }

  Future<void> openSettings() => Geolocator.openAppSettings();

  /// Amène le joueur là où corriger [access] : demande de permission ou réglages Android.
  Future<void> fix(LocationAccess access) async {
    switch (access) {
      case LocationAccess.serviceOff:
        await Geolocator.openLocationSettings();
      case LocationAccess.deniedForever:
        await openSettings();
      case LocationAccess.denied:
        await ensureAccess();
      case LocationAccess.granted:
        break;
    }
  }
}
