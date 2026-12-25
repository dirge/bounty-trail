import 'dart:async';

import 'package:bounty_trail/screens/game_screen.dart';
import 'package:bounty_trail/services/address_service.dart';
import 'package:bounty_trail/screens/lobby_screen.dart';
import 'package:bounty_trail/services/game_service.dart';
import 'package:bounty_trail/services/location_service.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/theme.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

class _Location extends PreviewLocationService {
  LocationAccess access = LocationAccess.granted;
  final streams = <StreamController<Position>>[];

  int asked = 0;

  @override
  Future<LocationAccess> ensureAccess() async {
    asked++;
    return access;
  }

  @override
  Future<LocationAccess> checkAccess() async => access;
  @override
  Stream<Position> positions({Duration every = const Duration(seconds: 10)}) {
    streams.add(StreamController<Position>());
    return streams.last.stream;
  }
}

class _Addresses extends AddressService {
  _Addresses(this.queries);
  final List<String> queries;

  @override
  Future<List<AddressMatch>> search(String query) async {
    queries.add(query);
    return query == 'nulle part' ? [] : [const AddressMatch(label: 'Place de la Mairie, Rennes', lat: 48.11, lng: -1.68)];
  }
}

class _Service extends PreviewGameService {
  final games = StreamController<Game?>.broadcast();
  int polls = 0;
  int sent = 0;
  bool offline = false;
  final zones = <GameZone>[];

  final queries = <String>[];
  @override
  AddressService get addresses => _Addresses(queries);

  @override
  Future<void> setZone(String code, GameZone zone) async => zones.add(zone);

  @override
  Stream<Game?> watchGame(String code) => games.stream;
  @override
  Future<Reveal> getReveal(String code) async {
    polls++;
    if (offline) throw StateError('réseau coupé');
    return Reveal(phase: 'hunt');
  }

  @override
  Future<void> sendPosition(String code, double lat, double lng, double accuracy, {int? battery}) async => sent++;
}

void main() {
  setUp(() => HuntMap.neutralBackground = true);
  tearDown(() => HuntMap.neutralBackground = false);

  Future<void> show(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: home));
    await tester.pump();
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) => tester.pumpWidget(const SizedBox());

  const zone = GameZone(lat: 48.8566, lng: 2.3522, radiusM: 750);
  Game game(String status, {GameZone? zone = zone, String hostUid = 'me'}) =>
      Game(code: 'DEMO', hostUid: hostUid, fugitiveUid: 'alice', status: status, zone: zone);

  testWidgets('le lancement attend que le GPS soit actif', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    final location = _Location()..access = LocationAccess.serviceOff;
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: location));
    service.games.add(game('lobby'));
    await tester.pump();
    await tester.pump();
    FilledButton start() => tester.widget(find.widgetWithText(FilledButton, 'Lancer la partie'));
    expect(start().onPressed, isNull);
    expect(find.text('Activer la localisation'), findsOneWidget);
    expect(find.textContaining('En attente du GPS de'), findsOneWidget);

    location.access = LocationAccess.granted;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(start().onPressed, isNotNull);

    location.access = LocationAccess.serviceOff; // coupé de nouveau avant le départ
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(start().onPressed, isNull);
    await close(tester);
  });

  testWidgets("l'organisateur place la zone ; sans elle, pas de lancement", (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: _Location()));
    service.games.add(game('lobby', zone: null));
    await tester.pump();
    await tester.pump();
    FilledButton start() => tester.widget(find.widgetWithText(FilledButton, 'Lancer la partie'));
    expect(start().onPressed, isNull);
    expect(find.byType(HuntMap), findsNothing);

    await tester.enterText(find.byType(TextField), 'nulle part');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.textContaining('Adresse introuvable'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'place de la mairie');
    expect(service.queries, ['nulle part']); // pas avant une pause dans la frappe
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(service.queries, ['nulle part', 'place de la mairie']);
    expect(service.zones, isEmpty); // il faut choisir un résultat
    await tester.tap(find.widgetWithText(ListTile, 'Place de la Mairie, Rennes'));
    await tester.pump();
    expect(service.zones.single.radiusM, defaultZoneRadiusM);
    expect(service.zones.single.lat, 48.11);
    expect(service.zones.single.lng, -1.68);

    service.games.add(game('lobby', zone: service.zones.single));
    await tester.pump();
    await tester.pump();
    expect(find.text('Zone de jeu : 750 m de rayon'), findsOneWidget);
    expect(find.byType(HuntMap), findsOneWidget);
    expect(start().onPressed, isNotNull);

    await tester.drag(find.byType(Slider), const Offset(400, 0));
    await tester.pump();
    expect(service.zones.last.radiusM, zoneRadiusRange.$2);
    await close(tester);
  });

  testWidgets("sur un écran de téléphone, les adresses trouvées sont visibles", (tester) async {
    tester.view.physicalSize = const Size(400, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: _Location()));
    service.games.add(game('lobby', zone: null));
    await tester.pump();
    await tester.pump();
    // Le champ est amené tout en bas de l'écran, comme quand on vient d'y arriver.
    expect(tester.getBottomLeft(find.byType(TextField)).dy, inInclusiveRange(540, 600)); // tout en bas
    await tester.enterText(find.byType(TextField), 'place de la mairie');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.widgetWithText(ListTile, 'Place de la Mairie, Rennes').hitTestable(), findsOneWidget);
    await close(tester);
  });

  testWidgets('une seule recherche par pause, et rien sous 3 caractères', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: _Location()));
    service.games.add(game('lobby', zone: null));
    await tester.pump();
    await tester.pump();
    for (final text in ['pl', 'pla', 'plac', 'place']) {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.pump(const Duration(milliseconds: 600));
    expect(service.queries, ['place']);
    await tester.enterText(find.byType(TextField), 'pl');
    await tester.pump(const Duration(milliseconds: 600));
    expect(service.queries, ['place']);
    expect(find.byType(ListTile, skipOffstage: false), findsNWidgets(3)); // les joueurs seuls
    await close(tester);
  });

  testWidgets("un invité voit la zone sans pouvoir la changer", (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: _Location()));
    service.games.add(game('lobby', hostUid: 'alice'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(HuntMap), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await close(tester);
  });

  testWidgets('la localisation est expliquée avant toute demande', (tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final location = _Location()..access = LocationAccess.denied;
    await show(tester, LobbyScreen(service: _Service(), code: 'DEMO', location: location));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('même quand l’application est fermée ou n’est pas utilisée'), findsOneWidget);
    expect(find.text('Politique de confidentialité'), findsOneWidget);
    expect(location.asked, 0);

    await tester.tap(find.text('Plus tard'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(location.asked, 0); // refus : aucune demande

    await close(tester);
    await show(tester, LobbyScreen(key: UniqueKey(), service: _Service(), code: 'DEMO', location: location));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Continuer'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(location.asked, 1);
    await close(tester);
  });

  testWidgets("une erreur Firestore ne ferme pas la partie en cours", (tester) async {
    final service = _Service();
    final location = _Location();
    await show(tester, LobbyScreen(service: service, code: 'DEMO', location: location));
    service.games.add(game('running'));
    await tester.pump();
    await tester.pump();
    service.games.addError(StateError('réseau coupé'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(GameScreen), findsOneWidget);
    expect(location.streams.length, 1);
    expect(location.streams.single.hasListener, isTrue);
    await close(tester);
  });

  testWidgets('le suivi repart après une erreur du GPS', (tester) async {
    final location = _Location();
    await show(tester, GameScreen(service: _Service(), code: 'DEMO', isFugitive: true, location: location));
    expect(location.streams.length, 1);
    location.streams.first.addError(const LocationServiceDisabledException());
    await tester.pump(const Duration(seconds: 5));
    // L'annulation de l'ancien abonnement se termine hors de l'horloge simulée.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
    expect(location.streams.length, 2);
    expect(location.streams.last.hasListener, isTrue);
    await close(tester);
  });

  testWidgets('GPS coupé : vieille position non renvoyée ; réseau coupé : interrogations maintenues', (tester) async {
    final service = _Service()..offline = true;
    final location = _Location();
    await show(tester, GameScreen(service: service, code: 'DEMO', isFugitive: true, location: location));
    location.access = LocationAccess.serviceOff;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Activer la localisation'), findsOneWidget);
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(service.sent, 0);
    expect(service.polls, greaterThanOrEqualTo(3));

    // Retour à l'écran : mise à jour immédiate.
    final before = service.polls;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(service.polls, before + 1);
    await close(tester);
  });
}
