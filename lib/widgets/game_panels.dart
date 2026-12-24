import 'package:material_ui/material_ui.dart';

import '../game_result.dart';
import '../services/game_service.dart' show CaptureRequest;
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
    this.ringTotal = 30,
    this.detail,
    this.trailing,
    this.danger = false,
  });

  final bool isFugitive;
  final String title;
  final String? value;
  final int? ringSeconds;
  final int ringTotal; // durée complète de l'anneau, en secondes (30 pour une apparition)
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
                  _Ring(seconds: ring, total: ringTotal, size: short ? 84 : 124, danger: danger),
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

/// Anneau qui se vide pendant une apparition (30 s, REVEAL_WINDOW_MS dans functions/schedule.js)
/// ou pendant les 10 s laissées au fugitif pour répondre à une capture.
class _Ring extends StatelessWidget {
  const _Ring({required this.seconds, required this.total, required this.size, required this.danger});

  final int seconds;
  final int total;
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
            value: (seconds / total).clamp(0, 1).toDouble(),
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

/// Capture (règles v0.6 §8), entre la carte et le bandeau du bas. Le chasseur demande la
/// capture quand il est à moins de 15 m ; le fugitif confirme ou conteste pendant 10 s.
/// Sans réponse, le serveur valide la capture.
class CaptureBar extends StatelessWidget {
  const CaptureBar({
    super.key,
    required this.isFugitive,
    this.pending,
    this.secondsLeft = 0,
    this.declined = false,
    this.busy = false,
    this.error,
    this.mine = false,
    this.safeBottom = false,
    this.onRequest,
    this.onAnswer,
  });

  final bool isFugitive;
  final CaptureRequest? pending; // demande en cours, s'il y en a une
  final int secondsLeft;
  final bool declined; // ma dernière demande a été contestée
  final bool busy;
  final String? error;
  final bool mine; // la demande en cours est la mienne (chasseur)
  final bool safeBottom; // dernier élément de l'écran : respecte la barre de gestes
  final VoidCallback? onRequest;
  final void Function(bool accept)? onAnswer;

  @override
  Widget build(BuildContext context) {
    final p = pending;
    final List<Widget> children;
    if (isFugitive) {
      if (p == null) return const SizedBox.shrink();
      children = [
        Text('${p.hunterName} demande à te capturer. Sans réponse, la capture est validée.',
            style: const TextStyle(fontSize: 18, height: 1.35)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: FilledButton(onPressed: busy ? null : () => onAnswer?.call(true), child: const Text('Je suis capturé'))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton(onPressed: busy ? null : () => onAnswer?.call(false), child: const Text('Contester'))),
        ]),
      ];
    } else if (p != null) {
      children = [
        Text(mine ? 'Demande envoyée : le fugitif a $secondsLeft s pour répondre.' : '${p.hunterName} tente de capturer le fugitif.',
            style: const TextStyle(fontSize: 18, height: 1.35)),
      ];
    } else {
      children = [
        if (declined)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('Le fugitif a contesté la capture.', style: TextStyle(fontSize: 16, color: AppColors.error)),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(error!, style: const TextStyle(fontSize: 16, color: AppColors.error)),
          ),
        FilledButton(onPressed: busy ? null : onRequest, child: const Text('Capturer le fugitif')),
      ];
    }
    return Material(
      color: AppColors.surface,
      child: SafeArea(
        top: false,
        bottom: safeBottom,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    );
  }
}

/// Fin de partie : verdict, cause et sort de la prime.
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
              if (!result.cancelled) ...[
                const Divider(),
                Row(children: [
                  const Expanded(child: Text('Prime en jeu', style: TextStyle(fontSize: 18, color: AppColors.muted))),
                  Text('${result.prizePct} %', style: displayStyle(30)),
                ]),
              ],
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

/// Bouton d'alerte (règles v0.6 §11), accessible pendant toute la partie. Un appui long le
/// déclenche, pour éviter les alertes parties d'une poche.
class DistressButton extends StatelessWidget {
  const DistressButton({super.key, required this.onTrigger, this.busy = false});

  final VoidCallback onTrigger;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      style: FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
      icon: const Icon(Icons.sos),
      label: Text(busy ? 'Envoi…' : 'Alerte'),
      onPressed: busy
          ? null
          : () => ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Maintiens le bouton appuyé pour donner l’alerte.'))),
      onLongPress: busy ? null : onTrigger,
    );
  }
}
