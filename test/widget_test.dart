import 'package:bounty_trail/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('affiche l\'écran d\'accueil', (tester) async {
    await tester.pumpWidget(const BountyTrailApp());
    expect(find.text('Créer une partie'), findsOneWidget);
    expect(find.text('Rejoindre une partie'), findsOneWidget);
  });
}
