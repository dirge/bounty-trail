import 'package:flutter/services.dart';

/// Particularités du téléphone. Code natif : MainActivity.kt.
class DeviceService {
  const DeviceService();

  static const _channel = MethodChannel('app.bountytrail/device');

  /// Huawei et Honor ferment les applis écran verrouillé, sauf réglage « Lancement
  /// d'applications » en gestion manuelle. Android ne permet pas de lire ce réglage.
  Future<bool> get closesLockedApps async {
    try {
      final maker = (await _channel.invokeMethod<String>('manufacturer') ?? '').toLowerCase();
      return maker == 'huawei' || maker == 'honor';
    } catch (_) {
      return false; // Chrome, tests
    }
  }

  /// Ouvre « Lancement d'applications », sinon la fiche de l'appli dans les réglages.
  Future<void> openLaunchSettings() async {
    try {
      await _channel.invokeMethod<void>('openLaunchSettings');
    } catch (_) {
      // Le chemin à suivre est aussi écrit à l'écran.
    }
  }
}
