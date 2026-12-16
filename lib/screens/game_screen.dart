import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../services/location_service.dart';

/// Partie en cours : envoie ma position et, pour un chasseur, affiche le cercle
/// du fugitif pendant les apparitions (30 s toutes les 10 min, règles v0.3 §5).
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
  late final LocationService _location = widget.location ?? LocationService();
  StreamSubscription<dynamic>? _gps;
  Timer? _poll;
  Timer? _tick;
  LocationAccess? _access;
  Reveal? _reveal;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startGps();
    _refresh();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _startGps() async {
    final access = await _location.ensureAccess();
    if (!mounted) return;
    setState(() => _access = access);
    if (access != LocationAccess.granted) return;
    _gps = _location.positions().listen((p) async {
      try {
        await widget.service.sendPosition(widget.code, p.latitude, p.longitude, p.accuracy);
      } catch (_) {
        // Un envoi raté est rattrapé par le suivant.
      }
    });
  }

  /// Interroge le serveur, puis programme le prochain appel à l'heure utile.
  Future<void> _refresh() async {
    _poll?.cancel();
    var wait = const Duration(seconds: 15);
    try {
      final r = await widget.service.getReveal(widget.code);
      if (!mounted) return;
      setState(() {
        _reveal = r;
        _error = null;
      });
      final now = DateTime.now();
      final target = r.circle != null ? r.revealEndsAt : r.nextRevealAt;
      if (target != null) wait = target.difference(now) + const Duration(milliseconds: 500);
      if (r.reason == 'no-position') wait = const Duration(seconds: 3);
      if (r.phase == 'over') return;
    } on GameException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    _poll = Timer(wait, _refresh);
  }

  @override
  void dispose() {
    _gps?.cancel();
    _poll?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _countdown(DateTime t) {
    final s = t.difference(DateTime.now()).inSeconds.clamp(0, 1 << 30);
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
          Text('${c.lat.toStringAsFixed(5)}, ${c.lng.toStringAsFixed(5)}', textAlign: TextAlign.center),
          Text('Rayon ${c.radiusM.round()} m', textAlign: TextAlign.center),
          if (r.revealEndsAt != null) Text('Disparaît dans ${_countdown(r.revealEndsAt!)}', textAlign: TextAlign.center),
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
    return Scaffold(
      appBar: AppBar(title: Text('Partie ${widget.code}')),
      body: ListView(padding: const EdgeInsets.all(24), children: children),
    );
  }
}
