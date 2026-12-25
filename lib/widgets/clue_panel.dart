import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../theme.dart';

extension ClueText on ClueType {
  String get title => switch (this) {
        ClueType.direction => 'Direction',
        ClueType.hotZone => 'Zone chaude',
        ClueType.close => 'Cercle serré',
      };

  String get effect => switch (this) {
        ClueType.direction => 'Où il se dirige depuis 5 minutes',
        ClueType.hotZone => 'La moitié du cercle où il se trouve',
        ClueType.close => '30 m de rayon, pendant 10 secondes',
      };
}

/// Liste des indices à acheter (règles v0.7 §6), posée sur le bas de la carte.
class CluePanel extends StatelessWidget {
  const CluePanel({super.key, required this.shop, required this.now, required this.onBuy, required this.onClose, this.busy = false, this.blocked, this.error});

  final ClueShop shop;
  final DateTime now; // horloge du serveur
  final void Function(ClueType) onBuy;
  final VoidCallback onClose;
  final bool busy;
  final String? blocked; // raison pour laquelle rien ne s'achète en ce moment
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('${shop.points} points', style: displayStyle(24))),
            IconButton(tooltip: 'Fermer les indices', icon: const Icon(Icons.close), onPressed: onClose),
          ]),
          if (blocked != null) Text(blocked!, style: const TextStyle(color: AppColors.error)),
          if (error != null) Text(error!, style: const TextStyle(color: AppColors.error)),
          for (final t in ClueType.values) _offer(t),
        ]),
      ),
    );
  }

  Widget _offer(ClueType type) {
    final wait = shop.readyAt[type]!.difference(now);
    final cost = shop.costs[type]!;
    final available = blocked == null && !busy && wait <= Duration.zero && shop.points >= cost;
    final seconds = (wait.inMilliseconds / 1000).ceil();
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(type.title),
      subtitle: Text(type.effect),
      trailing: FilledButton(
        onPressed: available ? () => onBuy(type) : null,
        child: Text(wait > Duration.zero ? '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}' : '$cost pts'),
      ),
    );
  }
}
