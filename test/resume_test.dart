import 'package:bounty_trail/main.dart';
import 'package:bounty_trail/screens/game_screen.dart';
import 'package:bounty_trail/screens/lobby_screen.dart';
import 'package:bounty_trail/services/device_service.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/services/session_store.dart';
import 'package:bounty_trail/theme.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Huawei extends DeviceService {
  @override
  Future<bool> get closesLockedApps async => true;
}

void main() {
  setUp(() => HuntMap.neutralBackground = true);
  tearDown(() => HuntMap.neutralBackground = false);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets("appli fermée en pleine partie : le redémarrage y ramène", (tester) async {
    final service = PreviewGameService();
    await service.session.saveGame('DEMO');
    await service.setFugitive('DEMO', 'me');
    await service.startGame('DEMO');
    await tester.pumpWidget(BountyTrailApp(service: service));
    await settle(tester);
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('Fugitif'), findsOneWidget);

    // Retour accidentel : la partie reste proposée sur l'accueil.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('Reprendre la partie DEMO'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('partie terminée : plus rien à reprendre', (tester) async {
    final service = PreviewGameService()..jumpTo(const Duration(minutes: 90), phase: 'over');
    await service.session.saveGame('DEMO');
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: GameScreen(service: service, code: 'DEMO', isFugitive: false),
    ));
    await settle(tester);
    expect(await service.session.currentGame(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Huawei : réglage expliqué jusqu\'à confirmation', (tester) async {
    final service = PreviewGameService();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: LobbyScreen(service: service, code: 'DEMO', device: _Huawei()),
    ));
    await settle(tester);
    expect(find.textContaining('Ton Huawei ferme les applis'), findsOneWidget);
    await tester.ensureVisible(find.text("C'est fait"));
    await tester.tap(find.text("C'est fait"));
    await settle(tester);
    expect(find.textContaining('Ton Huawei ferme les applis'), findsNothing);
    expect(await service.session.launchTipDone(), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  test('partie mémorisée, puis oubliée après 6 h', () async {
    SharedPreferences.setMockInitialValues({});
    const store = SessionStore();
    await store.saveGame('ABCD');
    expect(await store.currentGame(), 'ABCD');
    final old = DateTime.now().subtract(const Duration(hours: 7)).millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({'game_code': 'ABCD', 'game_saved_at': old});
    expect(await store.currentGame(), isNull);
  });
}
