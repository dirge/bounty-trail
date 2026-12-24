import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart' show DistressAlert;
import '../theme.dart';
import 'game_panels.dart';
import 'hunt_map.dart';

/// Partie arrêtée par le bouton d'alerte (règles v0.6 §11) : qui est en difficulté et où.
class DistressPanel extends StatelessWidget {
  const DistressPanel({
    super.key,
    required this.alerts,
    required this.onExit,
    this.onDistress,
    this.myUid,
    this.me,
    this.meColor = AppColors.hunter,
    this.error,
    this.busy = false,
  });

  final List<DistressAlert> alerts;
  final String? myUid;
  final LatLng? me;
  final Color meColor;
  final String? error;
  final bool busy;
  final VoidCallback? onDistress; // null : j'ai déjà donné l'alerte
  final VoidCallback onExit;

  String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _line(DistressAlert a) {
    final at = a.positionAt;
    if (a.uid == myUid) return 'Les autres joueurs ont été prévenus${at == null ? ', sans position.' : ' et voient ta position.'}';
    return at == null ? '${a.name} : position inconnue, appelle.' : '${a.name} : position de ${_clock(at)}.';
  }

  @override
  Widget build(BuildContext context) {
    final others = [for (final a in alerts) if (a.uid != myUid) a];
    final title = others.isNotEmpty
        ? '${others.map((a) => a.name).join(', ')} : besoin d’aide'
        : alerts.isNotEmpty
            ? 'Alerte envoyée'
            : 'Alerte';
    return Column(children: [
      Material(
        color: AppColors.danger,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white, fontSize: 18, height: 1.3),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(title, style: displayStyle(40)),
                const SizedBox(height: 6),
                const Text('La partie est arrêtée pour tous.'),
                for (final a in alerts) Text(_line(a)),
              ]),
            ),
          ),
        ),
      ),
      Expanded(
        child: HuntMap(
          me: me,
          meColor: meColor,
          alerts: [for (final a in others) if (a.lat != null && a.lng != null) LatLng(a.lat!, a.lng!)],
        ),
      ),
      Material(
        color: AppColors.background,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('En cas d’urgence, appelle le 112.', style: TextStyle(fontSize: 18)),
              if (error != null) Text(error!, style: const TextStyle(fontSize: 16, color: AppColors.error)),
              const SizedBox(height: 12),
              if (onDistress != null) ...[
                DistressButton(busy: busy, onTrigger: onDistress!),
                const SizedBox(height: 8),
              ],
              OutlinedButton(onPressed: onExit, child: const Text("Retour à l'accueil")),
            ]),
          ),
        ),
      ),
    ]);
  }
}
