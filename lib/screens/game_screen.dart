import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../services/location_service.dart';
import '../widgets/background_setup.dart';
import '../widgets/hunt_map.dart';

/// Partie en cours : envoie ma position et, pour un chasseur, affiche le cercle
/// du fugitif pendant les apparitions (30 s, intervalle réglé à la création, règles v0.3 §5).
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.service, required this.code, required this.isFugitive, this.location});

  final GameService service;
  final String code;
  final bool isFugitive;
  final LocationService? location;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late final LocationService _location = widget.location ?? widget.service.locationOverride ?? LocationService();
  StreamSubscription<dynamic>? _gps;
  Timer? _poll;
  Timer? _tick;
  LocationAccess? _access;
  Timer? _heartbeat;
  Reveal? _reveal;
  LatLng? _me;
  double _lastAccuracy = 0;
  DateTime? _lastSent;
  // Décalage entre l'horloge du serveur et celle du téléphone (les 30 s d'apparition
  // sont trop courtes pour tolérer une horloge qui avance ou retarde).
  Duration _skew = Duration.zero;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startGps();
    _refresh();
    // Le GPS ne signale pas un joueur immobile : on renvoie sa position toutes les 30 s,
    // sinon le serveur la juge trop ancienne et ne peut pas fabriquer le cercle.
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
      final me = _me;
      final sent = _lastSent;
      if (me != null && (sent == null || DateTime.now().difference(sent) > const Duration(seconds: 25))) {
        _send(me.latitude, me.longitude, _lastAccuracy);
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _startGps() async {
    final access = await _location.ensureAccess();
    if (!mounted) return;
    setState(() => _access = access);
    if (access != LocationAccess.granted) return;
    // Permissions pour continuer écran verrouillé (Android) ; le jeu démarre même si on les remet à plus tard.
    await showBackgroundSetup(context, _location);
    if (!mounted || _reveal?.phase == 'over') return;
    _gps?.cancel();
    _gps = _location.positions().listen((p) {
      if (mounted) {
        setState(() {
          _me = LatLng(p.latitude, p.longitude);
          _lastAccuracy = p.accuracy;
        });
      }
      _send(p.latitude, p.longitude, p.accuracy);
    });
  }

  Future<void> _send(double lat, double lng, double accuracy) async {
    _lastSent = DateTime.now();
    try {
      await widget.service.sendPosition(widget.code, lat, lng, accuracy);
    } catch (_) {
      // Un envoi raté est rattrapé par le suivant.
    }
  }

  DateTime get _now => DateTime.now().add(_skew);

  /// Interroge le serveur, puis programme le prochain appel à l'heure utile.
  Future<void> _refresh() async {
    _poll?.cancel();
    var wait = const Duration(seconds: 15);
    try {
      final r = await widget.service.getReveal(widget.code);
      if (!mounted) return;
      if (r.serverNow != null) _skew = r.serverNow!.difference(DateTime.now());
      setState(() {
        _reveal = r;
        _error = null;
      });
      final now = _now;
      final target = r.circle != null ? r.revealEndsAt : r.nextRevealAt;
      if (target != null) wait = target.difference(now) + const Duration(milliseconds: 500);
      if (r.reason == 'no-position' || r.reason == 'stale-position') wait = const Duration(seconds: 3);
      if (r.phase == 'over') {
        // Fin de partie : on arrête le suivi (et donc le service de premier plan et sa notification).
        _stopTracking();
        return;
      }
    } on GameException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    _poll = Timer(wait, _refresh);
  }

  void _stopTracking() {
    _gps?.cancel();
    _gps = null;
    _heartbeat?.cancel();
  }

  @override
  void dispose() {
    _stopTracking();
    _poll?.cancel();
    _tick?.cancel();
    _heartbeat?.cancel();
    super.dispose();
  }

  String _countdown(DateTime t) {
    final s = t.difference(_now).inSeconds.clamp(0, 1 << 30);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final r = _reveal;
    final children = <Widget>[
      Icon(widget.isFugitive ? Icons.directions_run : Icons.search, size: 64),
      Text(widget.isFugitive ? 'Tu es le fugitif' : 'Tu es chasseur',
          style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 16),
    ];
    if (_access != null && _access != LocationAccess.granted) {
      children.addAll([
        Text(
          _access == LocationAccess.serviceOff
              ? 'Active la localisation du téléphone pour jouer.'
              : 'La position est indispensable pour jouer.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () async {
            if (_access == LocationAccess.deniedForever || _access == LocationAccess.serviceOff) {
              await _location.openSettings();
            }
            await _startGps();
          },
          child: Text(_access == LocationAccess.denied ? 'Autoriser la position' : 'Ouvrir les réglages'),
        ),
        const SizedBox(height: 16),
      ]);
    }
    if (_error != null) children.add(Text(_error!, textAlign: TextAlign.center));
    if (r != null) {
      if (r.phase == 'over') {
        children.add(const Text('Fin du temps imparti.', textAlign: TextAlign.center));
      } else if (r.circle != null) {
        final c = r.circle!;
        children.addAll([
          Text('Le fugitif est dans ce cercle', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          Text('Rayon ${c.radiusM.round()} m', textAlign: TextAlign.center),
          if (r.revealEndsAt != null) Text('Disparaît dans ${_countdown(r.revealEndsAt!)}', textAlign: TextAlign.center),
        ]);
      } else if (r.reason != null && !widget.isFugitive) {
        children.addAll([
          Text('Apparition en cours, mais le cercle est indisponible.',
              style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          Text(
            r.reason == 'stale-position'
                ? "Le fugitif n'a pas envoyé sa position depuis plus de 3 min (app en arrière-plan, écran verrouillé ou GPS coupé ?)."
                : "Le fugitif n'a encore envoyé aucune position.",
            textAlign: TextAlign.center,
          ),
        ]);
      } else if (r.nextRevealAt != null) {
        final label = widget.isFugitive ? 'Prochaine apparition du cercle chez les chasseurs' : 'Prochaine apparition du cercle';
        children.add(Text('$label dans ${_countdown(r.nextRevealAt!)}', textAlign: TextAlign.center));
        if (r.phase == 'headstart') {
          children.add(Text(widget.isFugitive ? 'Tu as de l\'avance : cours !' : 'Le fugitif a de l\'avance, patiente.',
              textAlign: TextAlign.center));
        }
      }
    }
    if (r != null) {
      // Ce que le serveur applique vraiment : permet de repérer des Cloud Functions pas à jour.
      children.add(const SizedBox(height: 16));
      children.add(Text(
        r.revealEveryMin == null
            ? 'Serveur pas à jour : redéploie les Cloud Functions.'
            : 'Serveur : cercle toutes les ${r.revealEveryMin} min, chasse de ${r.huntMin} min',
        style: Theme.of(context).textTheme.bodySmall,
        textAlign: TextAlign.center,
      ));
    }
    // Pas de Scaffold/AppBar ici : le LobbyScreen qui m'héberge fournit déjà le titre.
    return Column(children: [
      Expanded(child: ListView(padding: const EdgeInsets.all(16), children: children)),
      // Carte : ma position et, pour un chasseur, le cercle pendant l'apparition.
      Expanded(
        flex: 2,
        child: HuntMap(me: _me, circle: widget.isFugitive ? null : r?.circle),
      ),
    ]);
  }
}
