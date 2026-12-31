import 'package:material_ui/material_ui.dart';

import '../services/location_service.dart';

/// Guide le joueur, en français, vers les réglages Android qui permettent au suivi de
/// continuer écran verrouillé : notification, position « Toujours autoriser », batterie.
/// Chaque étape est expliquée avant d'ouvrir la demande système, et peut être remise à plus tard.
Future<void> showBackgroundSetup(BuildContext context, LocationService location) async {
  var status = await location.backgroundStatus();
  if (status.complete || !context.mounted) return;

  Future<bool> ask(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Plus tard')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok == true && context.mounted;
  }

  if (!status.notifications &&
      await ask(
        'Notification de partie',
        'Pendant la partie, Android affiche une notification « Partie en cours ». '
            'C\'est elle qui permet à l\'appli de continuer à t\'envoyer ta position écran verrouillé. '
            'Autorise les notifications à l\'étape suivante.',
        'Continuer',
      )) {
    await location.requestNotifications();
  }

  if (!context.mounted) return;
  status = await location.backgroundStatus();
  if (!status.always &&
      await ask(
        'Position en arrière-plan',
        'Le cercle du fugitif n\'existe que si sa position est envoyée, même écran verrouillé. '
            'À l\'étape suivante, choisis « Toujours autoriser » (sur certains téléphones : '
            '« Autoriser tout le temps »). Les chasseurs ne voient que des zones approximatives ; '
            'ta position exacte n\'est partagée que si tu déclenches l\'alerte.',
        'Continuer',
      )) {
    final granted = await location.requestAlways();
    if (!granted && context.mounted) {
      // Android n'affiche parfois plus la boîte : il faut alors passer par les réglages de l'appli.
      if (await ask(
        'Réglage à changer à la main',
        'Ouvre les réglages de l\'appli, puis « Autorisations » > « Position » > « Toujours autoriser ».',
        'Ouvrir les réglages',
      )) {
        await location.openSettings();
      }
    }
  }

  if (!context.mounted) return;
  status = await location.backgroundStatus();
  if (!status.batteryUnrestricted &&
      await ask(
        'Économie de batterie',
        'Certains téléphones coupent les applis écran verrouillé pour économiser la batterie. '
            'Pour éviter que le suivi s\'arrête en pleine partie, accepte de ne pas optimiser la batterie pour Bounty Trail.',
        'Continuer',
      )) {
    await location.requestBatteryExemption();
  }
}
