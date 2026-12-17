// Génère des captures d'écran PNG des écrans principaux avec les données factices
// du mode aperçu. Lancé seulement avec `--dart-define=SCREENSHOTS_DIR=<dossier>` (CI) ;
// sans cela les tests sont ignorés.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bounty_trail/main.dart';
import 'package:bounty_trail/services/preview_services.dart';
import 'package:bounty_trail/widgets/hunt_map.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _dir = String.fromEnvironment('SCREENSHOTS_DIR');

Future<void> _loadFont(String family, String path) async {
  final bytes = await File(path).readAsBytes();
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// Charge les vraies polices du SDK Flutter (sinon flutter_test affiche des carrés).
Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final fonts = '$root/bin/cache/artifacts/material_fonts';
  await _loadFont('Roboto', '$fonts/Roboto-Regular.ttf');
  await _loadFont('MaterialIcons', '$fonts/MaterialIcons-Regular.otf');
}

Future<void> _shoot(WidgetTester tester, GlobalKey key, String name) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1);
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
    tester.view.physicalSize = const Size(412, 800);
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
    await tester.enterText(find.byType(TextField).first, 'Toi');
    await tester.tap(find.text('Créer une partie'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '2-salle-attente');

    // Choisir Alice comme fugitive (Toi = chasseur), puis lancer.
    await tester.tap(find.text('Alice'));
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '3-salle-attente-fugitif-choisi');
    await tester.tap(find.text('Lancer la partie'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // Fenêtre de configuration en arrière-plan éventuelle : tout est accordé en aperçu.
    await tester.pump(const Duration(seconds: 1));
    await _shoot(tester, key, '4-partie-attente-cercle');

    // Le cercle du fugitif apparaît à la prochaine interrogation du serveur (factice).
    service.skipToCircle();
    for (var i = 0; i < 35; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(milliseconds: 500));
    await _shoot(tester, key, '5-partie-cercle-visible');

    // Démonter pour arrêter les timers.
    await tester.pumpWidget(const SizedBox());
  });
}
