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

/// Serveur factice qui renvoie toujours la même réponse, avec une demande de capture éventuelle.
class _FixedService extends PreviewGameService {
  _FixedService(this.reveal, {this.capture, this.zone});
  final Reveal reveal;
  final GameZone? zone;
  final CaptureRequest? capture;
  final requests = <String>[];
  final answers = <bool>[];
  final abandons = <String>[];
  final departures = <String>[];
  String? refusal; // message d'un refus du serveur

  @override
  Future<Reveal> getReveal(String code) async => reveal;
  @override
  Stream<Game?> watchGame(String code) => Stream.value(Game(code: code, hostUid: 'me', status: 'running', capture: capture, zone: zone));
  @override
  Future<void> requestCapture(String code) async {
    requests.add(code);
    if (refusal != null) throw GameException(refusal!);
  }

  @override
  Future<void> answerCapture(String code, {required bool accept}) async => answers.add(accept);
  @override
  Future<void> abandon(String code) async => abandons.add(code);
  @override
  Future<void> leave(String code) async => departures.add(code);
}

void main() {
  setUp(() => HuntMap.neutralBackground = true);
  tearDown(() => HuntMap.neutralBackground = false);

  Future<_FakeVibration> open(WidgetTester tester, Reveal reveal, {required bool fugitive, Size? size, _FixedService? service}) async {
    tester.view.physicalSize = size ?? const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vibration = _FakeVibration();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: GameScreen(service: service ?? _FixedService(reveal), code: 'DEMO', isFugitive: fugitive, vibration: vibration),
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

  testWidgets('le chasseur demande la capture, le serveur peut la refuser', (tester) async {
    final reveal = Reveal(phase: 'hunt', nextRevealAt: after(60), huntEndsAt: after(3000));
    final service = _FixedService(reveal)..refusal = "Le fugitif n'est pas à portée (15 m).";
    await open(tester, reveal, fugitive: false, service: service);
    await tester.tap(find.text('Capturer le fugitif'));
    await tester.pump();
    expect(service.requests, ['DEMO']);
    expect(find.text("Le fugitif n'est pas à portée (15 m)."), findsOneWidget);
    await close(tester);
  });

  testWidgets('le fugitif voit la demande et peut confirmer ou contester', (tester) async {
    final reveal = Reveal(phase: 'hunt', nextRevealAt: after(60), huntEndsAt: after(3000));
    final capture = CaptureRequest(state: 'pending', hunterUid: 'alice', hunterName: 'Alice', expiresAt: after(8));
    final service = _FixedService(reveal, capture: capture);
    final v = await open(tester, reveal, fugitive: true, service: service);
    expect(find.text('Alice est sur toi'), findsOneWidget);
    expect(find.textContaining('Alice demande à te capturer'), findsOneWidget);
    expect(find.text('Capturer le fugitif'), findsNothing); // pas de bouton de capture pour le fugitif
    expect(v.warnings, 1);
    await tester.tap(find.text('Contester'));
    await tester.pump();
    await tester.tap(find.text('Je suis capturé'));
    await tester.pump();
    expect(service.answers, [false, true]);
    await close(tester);
  });

  testWidgets("une demande dont la fenêtre est écoulée n'affiche plus rien", (tester) async {
    final reveal = Reveal(phase: 'hunt', nextRevealAt: after(60), huntEndsAt: after(3000));
    final capture = CaptureRequest(state: 'pending', hunterUid: 'alice', hunterName: 'Alice', expiresAt: after(-2));
    await open(tester, reveal, fugitive: true, service: _FixedService(reveal, capture: capture));
    expect(find.textContaining('demande à te capturer'), findsNothing);
    await close(tester);
  });

  testWidgets("le fugitif n'abandonne qu'après deux confirmations", (tester) async {
    final reveal = Reveal(phase: 'hunt', nextRevealAt: after(9), huntEndsAt: after(3000));
    final service = _FixedService(reveal);
    await open(tester, reveal, fugitive: true, service: service);
    expect(tester.takeException(), isNull); // le bouton tient sur un petit écran, alerte comprise
    await tester.tap(find.text('Abandonner'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Rester'));
    await tester.pump(const Duration(seconds: 1));
    expect(service.abandons, isEmpty);
    await tester.tap(find.text('Abandonner'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Abandonner').last);
    await tester.pump(const Duration(seconds: 1));
    expect(service.abandons, isEmpty);
    await tester.tap(find.text('Confirmer'));
    await tester.pump(const Duration(seconds: 1));
    expect(service.abandons, ['DEMO']);
    await close(tester);
  });

  testWidgets('un chasseur quitte la partie après confirmation', (tester) async {
    final reveal = Reveal(phase: 'hunt', nextRevealAt: after(60), huntEndsAt: after(3000));
    final service = _FixedService(reveal);
    await open(tester, reveal, fugitive: false, service: service);
    expect(find.text('Abandonner'), findsNothing);
    await tester.tap(find.text('Quitter la partie'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Quitter'));
    await tester.pump(const Duration(seconds: 1));
    expect(service.departures, ['DEMO']);
    expect(service.abandons, isEmpty);
    await close(tester);
  });

  testWidgets('signal perdu : le chasseur voit la dernière position connue et la prime', (tester) async {
    final last = Circle(lat: 48.85, lng: 2.35, radiusM: 150);
    await open(tester, Reveal(phase: 'hunt', prizePct: 90, signalLostMs: 180000, signalLostSince: after(-180), lastKnown: last, lastKnownAt: after(-180), huntEndsAt: after(3000)), fugitive: false);
    expect(find.text('Signal du fugitif perdu'), findsOneWidget);
    expect(find.textContaining('Dernière position connue à'), findsOneWidget);
    expect(find.text('Prime 90 %'), findsOneWidget);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).circle, same(last));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('signal perdu : le fugitif est alerté, sans cercle', (tester) async {
    final v = await open(tester, Reveal(phase: 'hunt', signalLostMs: 100000, signalLostSince: after(-100), huntEndsAt: after(3000)), fugitive: true);
    expect(find.text('Ton signal est perdu'), findsOneWidget);
    expect(find.textContaining('sur 5:00'), findsOneWidget);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).circle, isNull);
    expect(v.warnings, 1);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  test('getReveal : perte de signal', () {
    final r = Reveal.fromMap({'phase': 'hunt', 'prizePct': 80, 'signalLostSince': 1000, 'lastKnown': {'lat': 1, 'lng': 2, 'radiusM': 75, 'at': 1000}});
    expect(r.prizePct, 80);
    expect(r.lastKnown!.radiusM, 75);
    expect(r.lastKnownAt!.millisecondsSinceEpoch, 1000);
  });

  test('getReveal : heure de fin de la chasse', () {
    expect(Reveal.fromMap({'phase': 'hunt', 'huntEndsAt': 7000}).huntEndsAt!.millisecondsSinceEpoch, 7000);
    expect(Reveal.fromMap({'phase': 'hunt'}).huntEndsAt, isNull);
  });
  testWidgets('fugitif hors zone : averti par son téléphone, compte à rebours de 60 s', (tester) async {
    // La position factice est à Paris : la zone, à Rennes, la laisse dehors.
    final service = _FixedService(Reveal(phase: 'hunt'), zone: const GameZone(lat: 48.11, lng: -1.68, radiusM: 750));
    final vibration = await open(tester, Reveal(phase: 'hunt'), fugitive: true, service: service);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Tu es hors de la zone'), findsOneWidget);
    expect(find.text('Reviens avant la fin du compte à rebours.'), findsOneWidget);
    expect(vibration.warnings, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fugitif dans la zone : aucune alerte', (tester) async {
    final service = _FixedService(Reveal(phase: 'hunt'), zone: const GameZone(lat: 48.8566, lng: 2.3522, radiusM: 750));
    final vibration = await open(tester, Reveal(phase: 'hunt'), fugitive: true, service: service);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Tu es hors de la zone'), findsNothing);
    expect(vibration.warnings, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('chasseur : fugitif hors zone, cercle affiché et prime', (tester) async {
    final reveal = Reveal(
      phase: 'hunt',
      prizePct: 80,
      outOfZoneSince: DateTime.now().subtract(const Duration(minutes: 3)),
      zoneCircle: Circle(lat: 48.857, lng: 2.353, radiusM: 150),
    );
    final vibration = await open(tester, reveal, fugitive: false);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Fugitif hors zone'), findsOneWidget);
    expect(find.text('Prime 80 %'), findsOneWidget);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).circle, reveal.zoneCircle);
    expect(vibration.reveals, 1);
    await tester.pumpWidget(const SizedBox());
  });

  ClueShop shop({int points = 30, List<Clue> clues = const []}) => ClueShop(
        points: points,
        costs: const {ClueType.direction: 15, ClueType.hotZone: 25, ClueType.close: 40},
        readyAt: {for (final t in ClueType.values) t: DateTime(0)},
        clues: clues,
      );

  testWidgets('chasseur : achat d’un indice selon ses points', (tester) async {
    final service = _FixedService(Reveal(phase: 'hunt', shop: shop()));
    await open(tester, service.reveal, fugitive: false, service: service);
    await tester.pump();
    await tester.tap(find.text('Indices · 30 pts'));
    await tester.pump();
    FilledButton buy(String label) => tester.widget(find.widgetWithText(FilledButton, label));
    expect(buy('15 pts').onPressed, isNotNull);
    expect(buy('25 pts').onPressed, isNotNull);
    expect(buy('40 pts').onPressed, isNull);
    await tester.tap(find.text('15 pts'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Il se dirigeait vers le nord-est'), findsOneWidget);
    expect(find.text('Indices · 75 pts'), findsOneWidget); // points du faux service après l’achat
    await tester.tap(find.byTooltip('Masquer l’indice'));
    await tester.pump();
    expect(find.textContaining('nord-est'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('zone chaude affichée sur la carte ; cercle serré périmé masqué', (tester) async {
    final circle = Circle(lat: 48.857, lng: 2.353, radiusM: 150);
    final hot = Clue(type: ClueType.hotZone, at: DateTime.now(), half: 'sud', circle: circle);
    final old = Clue(type: ClueType.close, at: DateTime.now(), circle: circle, expiresAt: DateTime.now().subtract(const Duration(seconds: 1)));
    await open(tester, Reveal(phase: 'hunt', shop: shop(clues: [hot])), fugitive: false);
    await tester.pump();
    expect(find.textContaining('Il est dans la moitié sud'), findsOneWidget);
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).clue, hot);
    await tester.pumpWidget(const SizedBox());
    await open(tester, Reveal(phase: 'hunt', shop: shop(clues: [old])), fugitive: false);
    await tester.pump();
    expect(tester.widget<HuntMap>(find.byType(HuntMap)).clue, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('fugitif : un leurre est posé après confirmation', (tester) async {
    final service = _FixedService(Reveal(phase: 'hunt', powers: const FugitivePowers(decoysLeft: 3, jamsLeft: 2)));
    await open(tester, service.reveal, fugitive: true, service: service);
    await tester.pump();
    await tester.tap(find.text('Capacités'));
    await tester.pump();
    expect(find.text('Leurre (3)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Poser'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
    await tester.tap(find.text('Annuler'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Leurre (3)'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Poser'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.widgetWithText(TextButton, 'Poser'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Leurre (2)'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Posé'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('apparition brouillée annoncée au chasseur', (tester) async {
    final reveal = Reveal(
      phase: 'hunt',
      jammed: true,
      circle: Circle(lat: 48.857, lng: 2.353, radiusM: 200),
      revealEndsAt: DateTime.now().add(const Duration(seconds: 20)),
    );
    await open(tester, reveal, fugitive: false);
    await tester.pump();
    expect(find.text('Signal brouillé'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

}
