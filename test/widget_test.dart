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
}
