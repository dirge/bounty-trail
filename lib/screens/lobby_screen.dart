import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../profile.dart';
import '../services/device_service.dart';
import '../services/game_service.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../widgets/background_setup.dart';
import '../widgets/hunt_map.dart';
import 'game_screen.dart';

/// Salle d'attente, puis partie en cours. C'est ici qu'on vérifie le GPS et les réglages
/// Android de chaque joueur : la partie ne démarre que si tous les téléphones sont prêts.
class LobbyScreen extends StatefulWidget {
  const LobbyScreen({super.key, required this.service, required this.code, this.location, this.device = const DeviceService()});

  final GameService service;
  final String code;
  final LocationService? location;
  final DeviceService device;

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late final LocationService _location = widget.location ?? widget.service.locationOverride ?? LocationService();
  late final Stream<Game?> _games = widget.service.watchGame(widget.code);
  late final Stream<List<Player>> _players = widget.service.watchPlayers(widget.code);
  Game? _running; // la partie, une fois lancée
  LocationAccess? _access;
  bool _backgroundReady = true;
  bool _launchTip = false; // Huawei / Honor : réglage à faire à la main
  bool? _sentReady; // dernier état enregistré sur ma fiche joueur
  String? _gpsError;
  bool _checking = false;
  bool _starting = false;
  LatLng? _me; // relevée une fois, pour me situer par rapport à la zone
  bool _locating = false;
  bool _placing = false; // organisateur : placement de la zone en cours
  double? _draggedRadius; // curseur en cours de réglage
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.service.session.saveGame(widget.code);
    _setup();
    _loadLaunchTip();
    // Le joueur peut couper ou activer le GPS à tout moment, y compris depuis le volet Android.
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _setup() async {
    try {
      await _location.ensureAccess();
    } catch (_) {
      // Le contrôle régulier affichera l'état réel.
    }
    await _check();
    if (_access == LocationAccess.granted) await _setupBackground();
  }

  Future<void> _loadLaunchTip() async {
    final tip = await widget.device.closesLockedApps && !await widget.service.session.launchTipDone();
    if (mounted && tip) setState(() => _launchTip = true);
  }

  Future<void> _setupBackground() async {
    if (!mounted) return;
    await showBackgroundSetup(context, _location);
    await _check();
  }

  Future<void> _check() async {
    // Partie lancée : GameScreen surveille lui-même le GPS.
    if (_checking || !mounted || _running != null) return;
    _checking = true;
    try {
      final access = await _location.checkAccess();
      final background = (await _location.backgroundStatus()).complete;
      if (!mounted) return;
      if (access != _access || background != _backgroundReady) {
        setState(() {
          _access = access;
          _backgroundReady = background;
        });
      }
      final ready = access == LocationAccess.granted;
      if (ready && _me == null) unawaited(_locate());
      if (ready != _sentReady) {
        await widget.service.setGpsReady(widget.code, ready);
        _sentReady = ready;
      }
      if (mounted && _gpsError != null) setState(() => _gpsError = null);
    } catch (e) {
      if (mounted) setState(() => _gpsError = "L'état de ton GPS n'a pas pu être envoyé, nouvel essai… ($e)");
    } finally {
      _checking = false;
    }
  }

  Future<LatLng?> _locate() async {
    if (_locating) return _me;
    _locating = true;
    try {
      final p = await _location.current();
      if (mounted) setState(() => _me = LatLng(p.latitude, p.longitude));
    } catch (_) {
      // Pas de position pour l'instant : la carte s'affiche sans moi.
    } finally {
      _locating = false;
    }
    return _me;
  }

  Future<void> _saveZone(GameZone zone) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.service.setZone(widget.code, zone);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text("La zone n'a pas pu être enregistrée, réessaie.")));
    }
  }

  /// Centre la zone sur la position actuelle de l'organisateur.
  Future<void> _centerZone(GameZone? current) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _placing = true);
    try {
      final p = await _location.current();
      if (!mounted) return;
      setState(() => _me = LatLng(p.latitude, p.longitude));
      await _saveZone(GameZone(lat: p.latitude, lng: p.longitude, radiusM: current?.radiusM ?? defaultZoneRadiusM.toDouble()));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Position introuvable, réessaie dehors.')));
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  List<Widget> _zoneSection(GameZone? zone, {required bool isHost}) {
    final radius = _draggedRadius ?? zone?.radiusM ?? defaultZoneRadiusM.toDouble();
    final shown = zone == null ? null : GameZone(lat: zone.lat, lng: zone.lng, radiusM: radius);
    return [
      Text(
        shown == null
            ? (isHost ? 'Zone de jeu : à définir depuis le milieu du terrain.' : "L'organisateur n'a pas encore défini la zone de jeu.")
            : 'Zone de jeu : ${radius.round()} m de rayon',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      if (shown != null) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(height: 220, child: HuntMap(zone: shown, me: _me, overview: true)),
        ),
        const SizedBox(height: 8),
      ],
      if (isHost) ...[
        if (zone != null)
          Slider(
            value: radius,
            min: zoneRadiusRange.$1.toDouble(),
            max: zoneRadiusRange.$2.toDouble(),
            divisions: (zoneRadiusRange.$2 - zoneRadiusRange.$1) ~/ 50,
            label: '${radius.round()} m',
            onChanged: (v) => setState(() => _draggedRadius = v),
            onChangeEnd: (v) async {
              await _saveZone(GameZone(lat: zone.lat, lng: zone.lng, radiusM: v));
              if (mounted) setState(() => _draggedRadius = null);
            },
          ),
        OutlinedButton(
          onPressed: _placing || _access != LocationAccess.granted ? null : () => _centerZone(zone),
          child: Text(zone == null ? 'Centrer la zone sur moi' : 'Recentrer la zone sur moi'),
        ),
      ],
      const SizedBox(height: 16),
    ];
  }

  Future<void> _start() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _starting = true);
    try {
      await widget.service.startGame(widget.code);
    } on GameException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _leave() async {
    _timer?.cancel();
    await widget.service.session.clearGame();
    await widget.service.leave(widget.code);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Game?>(
      stream: _games,
      builder: (context, gameSnap) {
        if (gameSnap.data?.status == 'running' || gameSnap.data?.status == 'over') _running = gameSnap.data;
        // Une fois la partie lancée, une erreur de connexion à Firestore ne doit pas
        // fermer l'écran de partie : cela arrêterait l'envoi de la position.
        final running = _running;
        if (running != null) {
          // La partie prend tout l'écran : elle a son propre Scaffold, sans AppBar.
          return GameScreen(
            service: widget.service,
            code: widget.code,
            isFugitive: widget.service.currentUid == running.fugitiveUid,
            location: _location,
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text('Partie ${widget.code}')),
          body: _lobby(gameSnap),
        );
      },
    );
  }

  Widget _lobby(AsyncSnapshot<Game?> gameSnap) {
    if (gameSnap.hasError) return const Center(child: Text('Erreur de connexion.'));
    if (!gameSnap.hasData && gameSnap.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    final game = gameSnap.data;
    if (game == null) {
      widget.service.session.clearGame();
      return const Center(child: Text("Cette partie n'existe plus."));
    }
    final myUid = widget.service.currentUid;
    final isHost = myUid == game.hostUid;
    return StreamBuilder<List<Player>>(
      stream: _players,
      builder: (context, playersSnap) {
        final players = playersSnap.data ?? const <Player>[];
        final waiting = [for (final p in players) if (!p.gpsReady) p.name];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Code à partager : ${widget.code}',
                style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              isHost ? 'Touche un joueur pour en faire le fugitif.' : "L'organisateur choisit le fugitif.",
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            for (final p in players)
              Card(
                child: ListTile(
                  leading: PlayerAvatar(color: p.color, avatar: p.avatar),
                  title: Text(p.name + (p.uid == myUid ? ' (toi)' : '')),
                  subtitle: Text(
                    p.uid == game.fugitiveUid ? 'Fugitif' : 'Chasseur',
                    style: TextStyle(color: AppColors.role(isFugitive: p.uid == game.fugitiveUid)),
                  ),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(p.gpsReady ? Icons.gps_fixed : Icons.gps_off,
                        size: 20, color: p.gpsReady ? AppColors.ink : AppColors.error),
                    const SizedBox(width: 6),
                    Text(p.gpsReady ? 'GPS prêt' : 'GPS pas prêt',
                        style: TextStyle(color: p.gpsReady ? AppColors.ink : AppColors.error)),
                  ]),
                  onTap: isHost ? () => widget.service.setFugitive(widget.code, p.uid) : null,
                ),
              ),
            const SizedBox(height: 16),
            ..._myPhone(),
            ..._zoneSection(game.zone, isHost: isHost),
            if (isHost) ...[
              if (waiting.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('En attente du GPS de : ${waiting.join(', ')}', textAlign: TextAlign.center),
                ),
              FilledButton(
                onPressed: !_starting && game.zone != null && game.fugitiveUid != null && players.length >= 2 && waiting.isEmpty ? _start : null,
                child: const Text('Lancer la partie'),
              ),
              const SizedBox(height: 12),
            ],
            OutlinedButton(onPressed: _leave, child: const Text('Quitter la partie')),
          ],
        );
      },
    );
  }

  /// Ce qu'il reste à régler sur ce téléphone.
  List<Widget> _myPhone() {
    final access = _access;
    return [
      if (access != null && access != LocationAccess.granted) ...[
        Text(access.message, style: const TextStyle(color: AppColors.error), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () async {
            await _location.fix(access);
            await _check();
          },
          child: Text(access.actionLabel),
        ),
        const SizedBox(height: 16),
      ] else if (access != null && !_backgroundReady) ...[
        const Text(
          'Écran verrouillé, le suivi risque de se couper : il manque un réglage Android.',
          style: TextStyle(color: AppColors.error),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _setupBackground, child: const Text('Terminer les réglages')),
        const SizedBox(height: 16),
      ],
      if (_launchTip) ...[
        const Text(
          'Ton Huawei ferme les applis écran verrouillé. Dans Paramètres > Batterie > '
          "Lancement d'applications, désactive la gestion automatique de Bounty Trail "
          'et laisse les trois options activées.',
          style: TextStyle(color: AppColors.error),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: widget.device.openLaunchSettings, child: const Text('Ouvrir ce réglage')),
        TextButton(
          onPressed: () {
            widget.service.session.setLaunchTipDone();
            setState(() => _launchTip = false);
          },
          child: const Text("C'est fait"),
        ),
        const SizedBox(height: 16),
      ],
      if (_gpsError != null) ...[
        Text(_gpsError!, style: const TextStyle(color: AppColors.error), textAlign: TextAlign.center),
        const SizedBox(height: 16),
      ],
    ];
  }
}
