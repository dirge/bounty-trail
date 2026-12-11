import 'package:material_ui/material_ui.dart';

void main() => runApp(const BountyTrailApp());

class BountyTrailApp extends StatelessWidget {
  const BountyTrailApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Bounty Trail',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bounty Trail')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Text('Chasse à l\'homme géolocalisée'),
            SizedBox(height: 24),
            FilledButton(onPressed: null, child: Text('Créer une partie')),
            SizedBox(height: 12),
            OutlinedButton(onPressed: null, child: Text('Rejoindre une partie')),
          ],
        ),
      ),
    );
  }
}
