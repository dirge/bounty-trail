import 'package:bounty_trail/game_result.dart';
import 'package:bounty_trail/screens/game_screen.dart';
import 'package:bounty_trail/services/game_service.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/services/vibration_service.dart';
import 'package:bounty_trail/theme.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeVibration extends VibrationService {
  int warnings = 0;
  int reveals = 0;
  @override
  Future<void> warning() async => warnings++;
  @override
  Future<void> reveal() async => reveals++;
}

/// Serveur factice qui renvoie toujours la même réponse.
class _FixedService extends PreviewGameService {
  _FixedService(this.reveal);
  final Reveal reveal;
  @override
  Future<Reveal> getReveal(String code) async => reveal;
}

void main() {
  setUp(() => HuntMap.neutralBackground = true);
  tearDown(() => HuntMap.neutralBackground = false);

  Future<_FakeVibration> open(WidgetTester tester, Reveal reveal, {required bool fugitive, Size? size}) async {
    tester.view.physicalSize = size ?? const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vibration = _FakeVibration();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: GameScreen(service: _FixedService(reveal), code: 'DEMO', isFugitive: fugitive, vibration: vibration),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    return vibration;
  }

  Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  DateTime after(int seconds) => DateTime.now().add(Duration(seconds: seconds));

  testWidgets('le fugitif est prévenu une seule fois avant le cercle', (tester) async {
    final v = await open(tester, Reveal(phase: 'hunt', nextRevealAt: after(9), huntEndsAt: after(3000)), fugitive: true);
    expect(find.text('Ton cercle apparaît dans'), findsOneWidget);
    expect(v.warnings, 1);
    await close(tester);
  });

  testWidgets("pas d'alerte trop tôt, ni pour un chasseur", (tester) async {
    var v = await open(tester, Reveal(phase: 'hunt', nextRevealAt: after(60)), fugitive: true);
    expect(v.warnings, 0);
    expect(find.textContaining('Fin dans'), findsNothing); // serveur pas à jour : ligne masquée
    await close(tester);
    v = await open(tester, Reveal(phase: 'hunt', nextRevealAt: after(9)), fugitive: false);
    expect(v.warnings, 0);
    expect(find.text('Prochaine apparition dans'), findsOneWidget);
    await close(tester);
  });

  testWidgets('cercle visible puis périmé', (tester) async {
    final circle = Circle(lat: 48.85, lng: 2.35, radiusM: 150);
    final v = await open(tester, Reveal(phase: 'hunt', circle: circle, revealEndsAt: after(20)), fugitive: false);
    expect(find.text('Il est dans ce cercle'), findsOneWidget);
    expect(find.text('300 m de diamètre'), findsOneWidget);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).circle, isNotNull);
    expect(v.reveals, 1);
    await close(tester);
    // Réponse restée à l'écran après la fin de la fenêtre (réseau coupé).
    await open(tester, Reveal(phase: 'hunt', circle: circle, revealEndsAt: after(-1)), fugitive: false);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).circle, isNull);
    await close(tester);
  });

  testWidgets('fin de partie, et écran en paysage sans débordement', (tester) async {
    await open(tester, Reveal(phase: 'over', huntMin: 90), fugitive: false);
    expect(find.text("Retour à l'accueil"), findsOneWidget);
    // Serveur pas à jour : pas de résultat, on garde « temps écoulé ».
    expect(find.text('Temps écoulé'), findsOneWidget);
    expect(find.text('DÉFAITE'), findsOneWidget);
    await close(tester);
    await open(tester, Reveal(phase: 'hunt', nextRevealAt: after(9), huntEndsAt: after(3000)),
        fugitive: true, size: const Size(800, 360));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets("l'écran de fin dit qui gagne et où va la prime", (tester) async {
    const capture = GameResult(cause: 'capture', winner: 'hunters', prize: 'capturer', capturerUid: 'me');
    await open(tester, Reveal(phase: 'over', result: capture), fugitive: false);
    expect(find.text('VICTOIRE'), findsOneWidget);
    expect(find.text('Capturé'), findsOneWidget);
    expect(find.text('Tu as capturé le fugitif : la prime est pour toi.'), findsOneWidget); // le faux service est « me »
    await close(tester);
    await open(tester, Reveal(phase: 'over', result: capture), fugitive: true);
    expect(find.text('DÉFAITE'), findsOneWidget);
    await close(tester);
    const panne = GameResult(cause: 'signal-breakdown', winner: 'none', prize: 'none');
    await open(tester, Reveal(phase: 'over', result: panne), fugitive: true, size: const Size(320, 480));
    expect(find.text('PARTIE ANNULÉE'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  test('getReveal : heure de fin de la chasse', () {
    expect(Reveal.fromMap({'phase': 'hunt', 'huntEndsAt': 7000}).huntEndsAt!.millisecondsSinceEpoch, 7000);
    expect(Reveal.fromMap({'phase': 'hunt'}).huntEndsAt, isNull);
  });
}
