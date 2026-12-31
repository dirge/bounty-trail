import 'package:bounty_trail/main.dart';
import 'package:bounty_trail/profile.dart';
import 'package:bounty_trail/services/game_service.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("affiche l'écran d'accueil", (tester) async {
    // Surface haute : la ListView ne construit pas les boutons hors écran.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BountyTrailApp(service: PreviewGameService()));
    await tester.pump();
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
    expect(Reveal.fromMap({'phase': 'hunt', 'circle': null}).circle, isNull);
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

  test('profil : les compteurs suivent les listes (et firestore.rules)', () {
    expect(profileColorCount, profileColors.length);
    expect(avatarCount, avatarIcons.length);
  });

  test('profil : aller-retour Firestore et index invalides', () {
    const p = PlayerProfile(name: 'Simon', color: 3, avatar: 5);
    final back = PlayerProfile.fromMap(p.toMap());
    expect((back.name, back.color, back.avatar), ('Simon', 3, 5));
    // Ancienne fiche sans couleur ni avatar, ou valeurs hors bornes : retombe sur 0.
    final old = PlayerProfile.fromMap({'name': 'Alice'});
    expect((old.color, old.avatar), (0, 0));
    final bad = PlayerProfile.fromMap({'name': 'Bob', 'color': 99, 'avatar': -1});
    expect((bad.color, bad.avatar), (0, 0));
  });

  testWidgets('créer et rejoindre ont chacun leur page', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BountyTrailApp(service: PreviewGameService()));
    await tester.pump();
    expect(find.text('Code de la partie'), findsNothing);
    expect(find.text('Durée de la chasse (min)'), findsNothing);

    await tester.tap(find.text('Créer une partie'));
    await tester.pumpAndSettle();
    expect(find.text('Durée de la chasse (min)'), findsOneWidget);
    expect(find.text('Code de la partie'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '5');
    await tester.tap(find.text('Créer la partie'));
    await tester.pumpAndSettle();
    expect(find.textContaining('doit être un entier'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rejoindre une partie'));
    await tester.pumpAndSettle();
    expect(find.text('Code de la partie'), findsOneWidget);
    expect(find.text('Durée de la chasse (min)'), findsNothing);
    await tester.enterText(find.byType(TextField), 'AB');
    await tester.tap(find.text('Rejoindre'));
    await tester.pumpAndSettle();
    expect(find.text('Le code a 4 lettres.'), findsOneWidget);
  });

  testWidgets('la création propose les valeurs par défaut et envoie celles saisies', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _RecordingService();
    await tester.pumpWidget(BountyTrailApp(service: service));
    await tester.pump();
    await tester.tap(find.text('Créer une partie'));
    await tester.pumpAndSettle();

    final fields = find.byType(TextField);
    expect(tester.widgetList<TextField>(fields).map((f) => f.controller!.text), ['90', '10', '3', '15', '300', '200', '100']);
    await tester.enterText(fields.at(3), '61');
    await tester.tap(find.text('Créer la partie'));
    await tester.pumpAndSettle();
    expect(find.textContaining('entre 5 et 60 secondes'), findsOneWidget);
    expect(service.settings, isNull);

    await tester.enterText(fields.at(3), '20');
    await tester.enterText(fields.at(6), '80');
    await tester.tap(find.text('Créer la partie'));
    await tester.pumpAndSettle();
    expect(service.settings!.toMap(), {
      ...const GameSettings().toMap(),
      'revealSec': 20,
      'diameter3M': 80,
    });
  });

  testWidgets("sans compte, l'accueil ne propose que la connexion Google", (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(BountyTrailApp(service: PreviewGameService()..account = null));
    await tester.pump();
    expect(find.text('Créer une partie'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Se connecter avec Google'));
    await tester.pumpAndSettle();
    expect(find.text('Toi'), findsOneWidget);
    expect(find.text('Ta couleur'), findsNothing);
    expect(find.text('Créer une partie'), findsOneWidget);

    await tester.tap(find.text('Se déconnecter'));
    await tester.pumpAndSettle();
    expect(find.text('Se connecter avec Google'), findsOneWidget);
  });

  testWidgets('suppression du compte : confirmée, puis retour à la connexion', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = PreviewGameService();
    await tester.pumpWidget(BountyTrailApp(service: service));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Supprimer mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Annuler'));
    await tester.pumpAndSettle();
    expect(service.account, isNotNull);

    await tester.tap(find.text('Supprimer mon compte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supprimer'));
    await tester.pumpAndSettle();
    expect(service.account, isNull);
    expect(find.text('Se connecter avec Google'), findsOneWidget);
  });

  test('nom Google ramené à la longueur d’un pseudo', () {
    expect(PlayerProfile.shortName('  Alice Martin '), 'Alice Martin');
    expect(PlayerProfile.shortName('Jean-Christophe de la Fontaine').length, lessThanOrEqualTo(20));
    expect(PlayerProfile.shortName(null), 'Joueur');
  });
}

class _RecordingService extends PreviewGameService {
  GameSettings? settings;

  @override
  Future<String> createGame(PlayerProfile profile, [GameSettings settings = const GameSettings()]) {
    this.settings = settings;
    return super.createGame(profile, settings);
  }
}
