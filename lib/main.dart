import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/game_service.dart';
import 'services/preview_services.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Aperçu de l'UI dans Chrome : `flutter run -d chrome --dart-define=UI_PREVIEW=true` (sans Firebase).
  if (!uiPreview) await Firebase.initializeApp();
  runApp(BountyTrailApp(service: uiPreview ? PreviewGameService() : GameService()));
}

class BountyTrailApp extends StatelessWidget {
  const BountyTrailApp({super.key, required this.service});

  final GameService service;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bounty Trail',
      debugShowCheckedModeBanner: false, // masquerait « Fin dans… » sur les APK de test
      theme: buildTheme(),
      home: HomeScreen(service: service),
    );
  }
}
