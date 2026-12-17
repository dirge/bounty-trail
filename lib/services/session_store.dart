import 'package:shared_preferences/shared_preferences.dart';

/// Ce que l'appli retient si Android la ferme : la partie en cours, pour la reprendre
/// au redémarrage, et les conseils déjà suivis. Une panne de stockage n'empêche pas de jouer.
class SessionStore {
  const SessionStore();

  /// Au-delà, la partie est forcément finie (avance de 10 min + chasse de 4 h au plus).
  static const maxAge = Duration(hours: 6);

  static const _code = 'game_code';
  static const _savedAt = 'game_saved_at';
  static const _launchTip = 'launch_tip_done';

  Future<void> saveGame(String code) => _try((p) async {
        await p.setString(_code, code);
        await p.setInt(_savedAt, DateTime.now().millisecondsSinceEpoch);
      });

  /// Code de la partie à reprendre, ou null.
  Future<String?> currentGame() => _try((p) async {
        final at = DateTime.fromMillisecondsSinceEpoch(p.getInt(_savedAt) ?? 0);
        return DateTime.now().difference(at) < maxAge ? p.getString(_code) : null;
      });

  Future<void> clearGame() => _try((p) => p.remove(_code));

  /// Le joueur a réglé le « Lancement d'applications » de son Huawei / Honor.
  Future<bool> launchTipDone() async => await _try((p) async => p.getBool(_launchTip)) ?? false;

  Future<void> setLaunchTipDone() => _try((p) => p.setBool(_launchTip, true));

  Future<T?> _try<T>(Future<T?> Function(SharedPreferences) action) async {
    try {
      return await action(await SharedPreferences.getInstance());
    } catch (_) {
      return null;
    }
  }
}

/// Version en mémoire : mode aperçu et tests.
class MemorySessionStore extends SessionStore {
  MemorySessionStore({this.code});

  String? code;
  bool tipDone = false;

  @override
  Future<void> saveGame(String code) async => this.code = code;
  @override
  Future<String?> currentGame() async => code;
  @override
  Future<void> clearGame() async => code = null;
  @override
  Future<bool> launchTipDone() async => tipDone;
  @override
  Future<void> setLaunchTipDone() async => tipDone = true;
}
