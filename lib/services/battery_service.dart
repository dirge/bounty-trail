import 'package:battery_plus/battery_plus.dart';

/// Niveau de batterie, joint aux positions : si le signal est perdu, le serveur distingue
/// ainsi une panne (sous 5 %) d'une faute (règles v0.6 §9).
class BatteryService {
  const BatteryService();

  /// En %, ou null si le téléphone ne le donne pas.
  Future<int?> level() async {
    try {
      return await Battery().batteryLevel;
    } catch (_) {
      return null;
    }
  }
}
