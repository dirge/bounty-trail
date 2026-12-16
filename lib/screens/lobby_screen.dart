import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import 'game_screen.dart';

class LobbyScreen extends StatelessWidget {
  const LobbyScreen({super.key, required this.service, required this.code});

  final GameService service;
  final String code;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Partie $code')),
      body: StreamBuilder<Game?>(
        stream: service.watchGame(code),
        builder: (context, gameSnap) {
          if (gameSnap.hasError) return const Center(child: Text('Erreur de connexion.'));
          if (!gameSnap.hasData && gameSnap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final game = gameSnap.data;
          if (game == null) return const Center(child: Text("Cette partie n'existe plus."));
          final myUid = service.currentUid;
          if (game.status == 'running') {
            return GameScreen(service: service, code: code, isFugitive: myUid == game.fugitiveUid);
          }
          final isHost = myUid == game.hostUid;
          return StreamBuilder<List<Player>>(
            stream: service.watchPlayers(code),
            builder: (context, playersSnap) {
              final players = playersSnap.data ?? const <Player>[];
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Code à partager : $code',
                      style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    isHost
                        ? 'Touche un joueur pour en faire le fugitif.'
                        : "L'organisateur choisit le fugitif.",
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  for (final p in players)
                    Card(
                      child: ListTile(
                        leading: Icon(p.uid == game.fugitiveUid ? Icons.directions_run : Icons.search),
                        title: Text(p.name + (p.uid == myUid ? ' (toi)' : '')),
                        subtitle: Text(p.uid == game.fugitiveUid ? 'Fugitif' : 'Chasseur'),
                        onTap: isHost ? () => service.setFugitive(code, p.uid) : null,
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (isHost)
                    FilledButton(
                      onPressed: game.fugitiveUid != null && players.length >= 2
                          ? () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await service.startGame(code);
                              } on GameException catch (e) {
                                messenger.showSnackBar(SnackBar(content: Text(e.message)));
                              }
                            }
                          : null,
                      child: const Text('Lancer la partie'),
                    ),
                  OutlinedButton(
                    onPressed: () async {
                      await service.leave(code);
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    child: const Text('Quitter la partie'),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
