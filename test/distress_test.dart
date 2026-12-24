import 'package:bounty_trail/screens/game_screen.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/theme.dart';
import 'package:bounty_trail/widgets/distress_panel.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => HuntMap.neutralBackground = true);
  tearDown(() => HuntMap.neutralBackground = false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('un appui court ne déclenche rien, un appui long arrête la partie', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = PreviewGameService();
    await service.session.saveGame('DEMO');
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: GameScreen(service: service, code: 'DEMO', isFugitive: true),
    ));
    await settle(tester);

    await tester.tap(find.text('Alerte'));
    await settle(tester);
    expect(find.byType(DistressPanel), findsNothing);
    expect(find.textContaining('Maintiens le bouton'), findsOneWidget);

    await tester.longPress(find.text('Alerte'));
    await settle(tester);
    expect(find.byType(DistressPanel), findsOneWidget);
    expect(find.text('Alerte envoyée'), findsOneWidget);
    expect(await service.session.currentGame(), 'DEMO'); // on doit pouvoir y revenir
    await tester.pumpWidget(const SizedBox());
  });
}
