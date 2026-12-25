import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../theme.dart';

/// Leurres et brouillages du fugitif (règles v0.8 §7), posés sur le bas de la carte.
class PowerPanel extends StatelessWidget {
  const PowerPanel({super.key, required this.powers, required this.now, required this.onUse, required this.onClose, this.busy = false, this.error});

  final FugitivePowers powers;
  final DateTime now; // horloge du serveur
  final void Function(Power) onUse;
  final VoidCallback onClose;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final ready = powers.jamReadyAt;
    final waiting = ready != null && now.isBefore(ready);
    final minutes = waiting ? (ready.difference(now).inSeconds / 60).ceil() : 0;
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(10),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Capacités', style: displayStyle(24))),
            IconButton(tooltip: 'Fermer les capacités', icon: const Icon(Icons.close), onPressed: onClose),
          ]),
          if (error != null) Text(error!, style: const TextStyle(color: AppColors.error)),
          _offer(
            'Leurre (${powers.decoysLeft})',
            powers.armed ? 'Posé : le prochain indice acheté sera faux' : 'Fausse le prochain indice acheté',
            powers.armed ? 'Posé' : 'Poser',
            !busy && !powers.armed && powers.decoysLeft > 0 ? () => onUse(Power.decoy) : null,
          ),
          _offer(
            'Brouillage (${powers.jamsLeft})',
            'La prochaine apparition remontre ton ancien cercle',
            waiting ? '$minutes min' : 'Brouiller',
            !busy && !waiting && powers.jamsLeft > 0 ? () => onUse(Power.jam) : null,
          ),
        ]),
      ),
    );
  }

  Widget _offer(String title, String effect, String action, VoidCallback? onPressed) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: Text(effect),
        trailing: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.fugitive, foregroundColor: AppColors.background),
          onPressed: onPressed,
          child: Text(action),
        ),
      );
}
