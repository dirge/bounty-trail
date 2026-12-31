// Génère des captures d'écran PNG des écrans principaux avec les données factices
// du mode aperçu. Lancé seulement avec `--dart-define=SCREENSHOTS_DIR=<dossier>` ;
// sans cela les tests sont ignorés.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bounty_trail/main.dart';
import 'package:bounty_trail/screens/game_screen.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/theme.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _dir = String.fromEnvironment('SCREENSHOTS_DIR');
// Taille logique et échelle : par défaut 412×800 en 1×. Pour le Play Store,
// `--dart-define=SCREENSHOTS_PLAY=true` donne du 9:16 en 1080×1920 (405×720 à 8/3).
const _play = bool.fromEnvironment('SCREENSHOTS_PLAY');
const _scale = _play ? 8 / 3 : 1.0;
// `--dart-define=SCREENSHOTS_FOLD=true` : captures pour appareils pliables
// (déplié 1:1 et 4:3, écran extérieur plié 10:16, plus un 3:4), voir `fold` ci-dessous.
const _fold = bool.fromEnvironment('SCREENSHOTS_FOLD');
// `--dart-define=SCREENSHOTS_MAP=true` : vraies tuiles OpenStreetMap (téléchargées avec `curl`,
// réseau requis) au lieu du fond neutre.
const _realMap = bool.fromEnvironment('SCREENSHOTS_MAP');

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = await File(path).readAsBytes();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Charge les vraies polices du SDK Flutter (sinon flutter_test affiche des carrés).
Future<void> _loadFonts() async {
  await _loadFont('Barlow', [
    for (final w in ['Medium', 'SemiBold', 'Bold']) 'assets/fonts/Barlow-$w.ttf',
  ]);
  await _loadFont('BarlowCondensed', ['assets/fonts/BarlowCondensed-Bold.ttf']);
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final fonts = '$root/bin/cache/artifacts/material_fonts';
  await _loadFont('Roboto', ['$fonts/Roboto-Regular.ttf']);
  await _loadFont('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
}

/// Tuiles OpenStreetMap téléchargées avec `curl` (flutter_test bloque le réseau de Dart).
class _CurlTileProvider extends TileProvider {
  _CurlTileProvider() : _dir = Directory.systemTemp.createTempSync('tuiles').path;
  final String _dir;
  final _images = <String, ImageProvider>{};

  @override
  ImageProvider getImage(TileCoordinates c, TileLayer options) {
    final name = '${c.z}-${c.x}-${c.y}';
    // Le même objet à chaque reconstruction, sinon l'image est rechargée sans fin.
    return _images.putIfAbsent(name, () {
      final file = File('$_dir/$name.png');
      if (!file.existsSync()) {
        Process.runSync('curl', [
          '-sf', '-A', 'bounty-trail-screenshots', '-o', file.path,
          'https://tile.openstreetmap.org/${c.z}/${c.x}/${c.y}.png',
        ]);
      }
      return MemoryImage(file.existsSync() ? file.readAsBytesSync() : Uint8List(0));
    });
  }
}

var _reloads = 0;

/// La carte saute du zoom 5 au zoom du cercle après le premier affichage ; dans flutter_test
/// les tuiles ne s'affichent alors pas sans rechargement forcé.
Future<void> _settleMap(WidgetTester tester) async {
  Future<void> wait(int n) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await wait(4);
  HuntMap.testReload = '${_reloads++}';
  await tester.pump(const Duration(milliseconds: 100));
  await wait(8);
}

Future<void> _shoot(WidgetTester tester, GlobalKey key, String name, {double scale = _scale}) async {
  if (_realMap) await _settleMap(tester);
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: scale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_dir).create(recursive: true);
    await File('$_dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  final skip = _dir.isEmpty;

  testWidgets('captures pliables', skip: skip || !_fold, (tester) async {
    await tester.runAsync(_loadFonts);
    HuntMap.neutralBackground = !_realMap;
    addTearDown(() => HuntMap.neutralBackground = false);
    if (_realMap) HuntMap.testTileProvider = _CurlTileProvider();
    addTearDown(() => HuntMap.testTileProvider = null);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;

    final key = GlobalKey();
    final service = PreviewGameService();

    Future<void> open(Size size, String name, Duration elapsed,
        {bool fugitive = false, String phase = 'hunt'}) async {
      tester.view.physicalSize = size;
      await service.setFugitive('DEMO', fugitive ? 'me' : 'alice');
      service.jumpTo(elapsed, phase: phase);
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: GameScreen(key: ValueKey(name), service: service, code: 'DEMO', isFugitive: fugitive),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    }

    // Tailles logiques ; l'échelle donne des PNG de 1920 px sur le grand côté.
    const unfolded11 = Size(960, 960); // déplié, 1:1 -> 1920×1920
    const unfolded43 = Size(960, 720); // déplié, 4:3 -> 1920×1440
    const unfolded34 = Size(720, 960); // déplié en portrait, 3:4 -> 1440×1920
    const outer1016 = Size(450, 720); // écran extérieur plié, 10:16 -> 1200×1920 (8/3)

    await open(unfolded11, 'p1', const Duration(seconds: 42));
    await _shoot(tester, key, 'pliable-01-deplie-1x1-cercle', scale: 2);
    await tester.tap(find.textContaining('Indices ·'));
    await tester.pump();
    await _shoot(tester, key, 'pliable-02-deplie-1x1-indices', scale: 2);

    await open(unfolded43, 'p3', const Duration(seconds: 42));
    await _shoot(tester, key, 'pliable-03-deplie-4x3-cercle', scale: 2);
    await open(unfolded43, 'p4', const Duration(seconds: 20), fugitive: true);
    await tester.tap(find.text('Capacités'));
    await tester.pump();
    await _shoot(tester, key, 'pliable-04-deplie-4x3-capacites', scale: 2);

    await open(outer1016, 'p5', const Duration(seconds: 42));
    await _shoot(tester, key, 'pliable-05-exterieur-10x16-cercle', scale: 8 / 3);
    await tester.tap(find.textContaining('Indices ·'));
    await tester.pump();
    await _shoot(tester, key, 'pliable-06-exterieur-10x16-indices', scale: 8 / 3);

    await open(unfolded34, 'p7', const Duration(minutes: 90), phase: 'over');
    await _shoot(tester, key, 'pliable-07-deplie-3x4-fin-de-partie', scale: 2);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('captures des écrans principaux', skip: skip || _fold, (tester) async {
    await tester.runAsync(_loadFonts);
    HuntMap.neutralBackground = !_realMap;
    addTearDown(() => HuntMap.neutralBackground = false);
    if (_realMap) HuntMap.testTileProvider = _CurlTileProvider();
    addTearDown(() => HuntMap.testTileProvider = null);
    tester.view.physicalSize = _play ? const Size(405, 720) : const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    final service = PreviewGameService();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: BountyTrailApp(service: service),
      ),
    );
    await tester.pump();
    await _shoot(tester, key, '1-accueil');

    // Créer une partie -> salle d'attente.
    await tester.tap(find.text('Créer une partie'));
    await tester.pumpAndSettle();
    await _shoot(tester, key, '1b-creer');
    await tester.tap(find.text('Créer la partie'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '2-salle-attente');

    await tester.scrollUntilVisible(find.byTooltip('Chercher'), 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.byType(TextField), 'Hôtel de Ville, Paris');
    await tester.tap(find.byTooltip('Chercher'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.scrollUntilVisible(find.byType(ListTile).last, 100, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.widgetWithText(ListTile, 'Hôtel de Ville, Paris'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '2b-salle-attente-zone');
    await tester.scrollUntilVisible(find.text('Alice'), -200, scrollable: find.byType(Scrollable).first);

    // Choisir Alice comme fugitive (Toi = chasseur), puis lancer.
    await tester.tap(find.text('Alice'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500)); // fin de l'animation du bouton
    await _shoot(tester, key, '3-salle-attente-fugitif-choisi');
    await tester.scrollUntilVisible(find.text('Lancer la partie'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Lancer la partie'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Fenêtre de configuration en arrière-plan éventuelle : tout est accordé en aperçu.
    await tester.pump(const Duration(seconds: 1));
    await _shoot(tester, key, '4-partie-attente-cercle');

    // Autres états de la partie : on recrée l'écran après avoir décalé l'horloge factice.
    Future<void> game(String name, Duration elapsed, {bool fugitive = false, String phase = 'hunt'}) async {
      await service.setFugitive('DEMO', fugitive ? 'me' : 'alice');
      service.jumpTo(elapsed, phase: phase);
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            home: GameScreen(key: ValueKey(name), service: service, code: 'DEMO', isFugitive: fugitive),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      await _shoot(tester, key, name);
    }

    await game('5-partie-cercle-visible', const Duration(seconds: 42));

    await game('9-indices', const Duration(seconds: 10));
    await tester.tap(find.textContaining('Indices ·'));
    await tester.pump();
    await _shoot(tester, key, '9a-indices-liste');
    await tester.tap(find.text('25 pts'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '9b-indices-zone-chaude');
    await game('6-partie-terminee', const Duration(minutes: 90), phase: 'over');
    await game('8-fugitif-alerte', const Duration(seconds: 20), fugitive: true);
    await tester.tap(find.text('Capacités'));
    await tester.pump();
    await _shoot(tester, key, '10-capacites');

    // Démonter pour arrêter les timers.
    await tester.pumpWidget(const SizedBox());
  });
}
