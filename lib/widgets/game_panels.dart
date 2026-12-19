import 'package:material_ui/material_ui.dart';

import '../game_result.dart';
import '../theme.dart';

/// Rôle du joueur, dans sa couleur.
class RoleLabel extends StatelessWidget {
  const RoleLabel({super.key, required this.isFugitive, this.color});

  final bool isFugitive;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.role(isFugitive: isFugitive);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(isFugitive ? Icons.directions_run : Icons.gps_fixed, color: c, size: 22),
      const SizedBox(width: 8),
      Text(isFugitive ? 'Fugitif' : 'Chasseur',
          style: TextStyle(color: c, fontSize: 18, fontWeight: FontWeight.w600)),
    ]);
  }
}

/// Bandeau du haut : l'information à lire d'un coup d'œil. Soit un grand compte à rebours
/// ([value]), soit l'anneau d'une apparition en cours ([ringSeconds]).
class GameHeader extends StatelessWidget {
  const GameHeader({
    super.key,
    required this.isFugitive,
    required this.title,
    this.value,
    this.ringSeconds,
    this.detail,
    this.trailing,
    this.danger = false,
  });

  final bool isFugitive;
  final String title;
  final String? value;
  final int? ringSeconds;
  final String? detail;
  final String? trailing;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final fg = danger ? Colors.white : AppColors.ink;
    // Écran bas (paysage, petit téléphone) : chiffres réduits pour laisser de la place à la carte.
    final short = MediaQuery.sizeOf(context).height < 600;
    final valueSize = short ? 64.0 : (danger ? 180.0 : 116.0);
    final ring = ringSeconds;
    return Material(
      color: danger ? AppColors.danger : AppColors.background,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: fg, fontSize: 18, height: 1.3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  RoleLabel(isFugitive: isFugitive, color: danger ? fg : null),
                  if (trailing != null)
                    Text(trailing!,
                        style: TextStyle(
                          fontSize: 16,
                          color: danger ? fg : AppColors.muted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        )),
                ],
              ),
              const SizedBox(height: 10),
              if (ring != null)
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: displayStyle(40)),
                      if (detail != null) ...[const SizedBox(height: 6), Text(detail!)],
                    ]),
                  ),
                  const SizedBox(width: 16),
                  _Ring(seconds: ring, size: short ? 84 : 124, danger: danger),
                ])
              else ...[
                Text(title, style: const TextStyle(fontSize: 20)),
                if (value != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(value!, style: displayStyle(valueSize), textScaler: TextScaler.noScaling),
                  ),
                if (detail != null) Text(detail!),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Anneau qui se vide pendant les 30 s d'une apparition.
class _Ring extends StatelessWidget {
  const _Ring({required this.seconds, required this.size, required this.danger});

  static const _windowSeconds = 30; // REVEAL_WINDOW_MS dans functions/schedule.js

  final int seconds;
  final double size;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Stack(fit: StackFit.expand, children: [
        Padding(
          padding: const EdgeInsets.all(5),
          child: CircularProgressIndicator(
            value: (seconds / _windowSeconds).clamp(0, 1).toDouble(),
            strokeWidth: 10,
            color: danger ? Colors.white : AppColors.hunter,
            backgroundColor: danger ? AppColors.dangerDark : AppColors.surface,
          ),
        ),
        Center(
          child: Text('$seconds s', style: displayStyle(size * 0.42), textScaler: TextScaler.noScaling),
        ),
      ]),
    );
  }
}

/// Bandeau du bas : consigne du moment, erreur éventuelle et action à portée de pouce.
class GameFooter extends StatelessWidget {
  const GameFooter({super.key, required this.message, this.error, this.debugInfo, this.actionLabel, this.onAction});

  final String message;
  final String? error;
  final String? debugInfo;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.background,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(message, style: const TextStyle(fontSize: 18, height: 1.35)),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: const TextStyle(fontSize: 16, color: AppColors.error)),
            ],
            if (debugInfo != null) ...[
              const SizedBox(height: 8),
              Text(debugInfo!, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 14),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Fin du temps imparti. La capture n'existe pas encore dans l'appli : on ne
/// prétend donc pas savoir si le fugitif s'est échappé.
class GameOverPanel extends StatelessWidget {
  const GameOverPanel({super.key, required this.isFugitive, required this.result, required this.onExit, this.myUid, this.huntMin});

  final bool isFugitive;
  final GameResult result;
  final String? myUid; // pour savoir si c'est moi qui ai capturé
  final int? huntMin;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(fontSize: 20, height: 1.4);
    return SafeArea(
      child: CustomScrollView(slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Align(alignment: Alignment.centerLeft, child: RoleLabel(isFugitive: isFugitive)),
              const Spacer(),
              Text(
                result.verdict(isFugitive: isFugitive).toUpperCase(),
                style: TextStyle(
                  color: result.won(isFugitive: isFugitive) ? AppColors.role(isFugitive: isFugitive) : AppColors.muted,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(height: 8),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(result.headline, style: displayStyle(92), textScaler: TextScaler.noScaling),
              ),
              const SizedBox(height: 18),
              Text(result.message(isFugitive: isFugitive, myUid: myUid), style: body),
              const Spacer(),
              if (huntMin != null) ...[
                const Divider(),
                Row(children: [
                  const Expanded(
                      child: Text('Durée de la chasse', style: TextStyle(fontSize: 18, color: AppColors.muted))),
                  Text('$huntMin min', style: displayStyle(30)),
                ]),
                const Divider(),
                const SizedBox(height: 16),
              ],
              const Text("La chasse est terminée. Ta position n'est plus envoyée.",
                  style: TextStyle(fontSize: 18, height: 1.4)),
              const SizedBox(height: 16),
              FilledButton(onPressed: onExit, child: const Text("Retour à l'accueil")),
            ]),
          ),
        ),
      ]),
    );
  }
}
