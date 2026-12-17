import 'package:flutter/services.dart';

/// Vibrations du téléphone, assez fortes pour être senties en marchant
/// (le retour haptique standard de Flutter est trop léger). Code natif : MainActivity.kt.
class VibrationService {
  const VibrationService();

  static const _channel = MethodChannel('app.bountytrail/vibration');

  /// Le cercle va apparaître dans 10 s (fugitif).
  Future<void> warning() => _play([0, 400, 150, 400, 150, 800]);

  /// Le cercle vient d'apparaître (chasseur).
  Future<void> reveal() => _play([0, 600]);

  /// Alternance pause / vibration, en millisecondes.
  Future<void> _play(List<int> pattern) async {
    try {
      await _channel.invokeMethod<void>('vibrate', pattern);
    } on MissingPluginException {
      // Pas de vibreur ici (Chrome, tests).
    } on PlatformException {
      // La vibration n'est qu'un renfort : l'écran suffit.
    }
  }
}
