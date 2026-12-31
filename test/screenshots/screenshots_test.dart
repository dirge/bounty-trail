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
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _dir = String.fromEnvironment('SCREENSHOTS_DIR');
// Taille logique et échelle : par défaut 412×800 en 1×. Pour le Play Store,
// `--dart-define=SCREENSHOTS_PLAY=true` donne du 9:16 en 1080×1920 (405×720 à 8/3).
const _play = bool.fromEnvironment('SCREENSHOTS_PLAY');
const _scale = _play ? 8 / 3 : 1.0;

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

Future<void> _shoot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _scale);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(_dir).create(recursive: true);
    await File('$_dir/$name.png').writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  final skip = _dir.isEmpty;

  testWidgets('captures des écrans principaux', skip: skip, (tester) async {
    await tester.runAsync(_loadFonts);
    HuntMap.neutralBackground = true;
    addTearDown(() => HuntMap.neutralBackground = false);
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
