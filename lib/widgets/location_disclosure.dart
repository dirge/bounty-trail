import 'package:material_ui/material_ui.dart';

import 'privacy_link.dart';

/// Information exigée par Google Play avant toute demande de position : « localisation »,
/// l'usage en arrière-plan et chaque fonction concernée. Renvoie false si le joueur remet à
/// plus tard : on ne demande alors aucune autorisation.
Future<bool> showLocationDisclosure(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Ta localisation'),
        content: const SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Bounty Trail collecte des données de localisation pour permettre le cercle du '
                'fugitif, la capture, la surveillance de la zone de jeu, la détection de la perte de '
                'signal et les indices, même quand l’application est fermée ou n’est pas utilisée, '
                'pendant une partie.\n\n'
                'Les chasseurs ne voient que des zones approximatives du fugitif. Ta position exacte '
                'n’est partagée avec les joueurs que si tu déclenches l’alerte. Les positions sont '
                'effacées à la fin de la partie (24 h après une alerte).'),
            PrivacyLink(),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Continuer')),
        ],
      ),
    ) ??
    false;
