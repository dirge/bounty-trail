import 'package:bounty_trail/main.dart';
import 'package:bounty_trail/services/game_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("affiche l'écran d'accueil", (tester) async {
    await tester.pumpWidget(BountyTrailApp(service: GameService()));
    expect(find.text('Créer une partie'), findsOneWidget);
    expect(find.text('Rejoindre une partie'), findsOneWidget);
  });

  test('validation du code à 4 lettres', () {
    expect(GameService.isValidCode(GameService.normalizeCode(' abcd ')), isTrue);
    expect(GameService.isValidCode('AB1D'), isFalse);
    expect(GameService.isValidCode('ABC'), isFalse);
  });

  test('lecture de la réponse getReveal', () {
    final r = Reveal.fromMap({
      'phase': 'hunt',
      'circle': {'lat': 48.85, 'lng': 2.35, 'radiusM': 150},
      'revealEndsAt': 1000,
      'nextRevealAt': null,
    });
    expect(r.circle!.radiusM, 150);
    expect(r.nextRevealAt, isNull);
    expect(Reveal.fromMap({'phase': 'headstart', 'circle': null}).circle, isNull);
    expect(Reveal.fromMap({'phase': 'hunt', 'now': 5000}).serverNow!.millisecondsSinceEpoch, 5000);
  });

  test('getReveal : paramètres appliqués par le serveur et raison', () {
    final r = Reveal.fromMap({
      'phase': 'hunt',
      'circle': null,
      'reason': 'stale-position',
      'config': {'huntMin': 60, 'revealEveryMin': 5},
    });
    expect(r.revealEveryMin, 5);
    expect(r.huntMin, 60);
    expect(r.reason, 'stale-position');
    // Ancien serveur : pas de config.
    expect(Reveal.fromMap({'phase': 'hunt'}).revealEveryMin, isNull);
  });
}
