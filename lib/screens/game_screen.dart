import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../services/location_service.dart';
import '../services/preview_services.dart' show uiPreview;
import '../services/vibration_service.dart';
import '../theme.dart';
import '../widgets/background_setup.dart';
import '../widgets/game_panels.dart';
import '../widgets/hunt_map.dart';

/// Partie en cours : envoie ma position et, pour un chasseur, affiche le cercle
/// du fugitif pendant les apparitions (30 s, intervalle réglé à la création, règles v0.3 §5).
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.service, required this.code, required this.isFugitive, this.location, this.vibration = const VibrationService()});

  final GameService service;
  final String code;
  final bool isFugitive;
  final LocationService? location;
  final VibrationService vibration;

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
  DateTime? _warnedFor; // apparition pour laquelle le fugitif a déjà été prévenu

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
      if (!mounted) return;
      _warnFugitive();
      setState(() {});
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
      if (r.circle != null && _reveal?.circle == null) widget.vibration.reveal();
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

  /// Vrai pendant les 10 s qui précèdent une apparition (règles v0.3 §5).
  bool get _revealImminent {
    final next = _reveal?.nextRevealAt;
    if (next == null || _reveal!.phase == 'over') return false;
    final left = next.difference(_now);
    return left > Duration.zero && left <= const Duration(seconds: 10);
  }

  void _warnFugitive() {
    if (!widget.isFugitive || !_revealImminent || _warnedFor == _reveal!.nextRevealAt) return;
    _warnedFor = _reveal!.nextRevealAt;
    widget.vibration.warning();
  }

  /// Secondes restantes, arrondies vers le haut : « 10 s » s'affiche bien à 10 s.
  int _secondsTo(DateTime t) => (t.difference(_now).inMilliseconds / 1000).ceil().clamp(0, 1 << 30);

  String _countdown(DateTime t) {
    final s = _secondsTo(t);
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final r = _reveal;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: r?.phase == 'over'
            ? GameOverPanel(
                isFugitive: widget.isFugitive,
                huntMin: r!.huntMin,
                onExit: () => Navigator.of(context).maybePop(),
              )
            : Column(children: [
                _header(r),
                Expanded(
                  child: HuntMap(
                    me: _me,
                    circle: !widget.isFugitive && _revealing ? r?.circle : null,
                    meColor: AppColors.role(isFugitive: widget.isFugitive),
                  ),
                ),
                _footer(r),
              ]),
      ),
    );
  }

  /// Apparition en cours. Jugé à l'heure du serveur : le cercle s'efface à temps même sans réseau.
  bool get _revealing {
    final end = _reveal?.revealEndsAt;
    return end != null && _now.isBefore(end);
  }

  Widget _header(Reveal? r) {
    GameHeader header(String title, {String? value, int? ring, String? detail, bool danger = false}) => GameHeader(
          isFugitive: widget.isFugitive,
          title: title,
          value: value,
          ringSeconds: ring,
          detail: detail,
          danger: danger,
          trailing: r?.phase == 'hunt' && r?.huntEndsAt != null ? 'Fin dans ${_countdown(r!.huntEndsAt!)}' : null,
        );

    if (r == null) return header('Connexion au serveur du jeu…');
    if (_revealing) {
      final left = _secondsTo(r.revealEndsAt!);
      if (widget.isFugitive) return header('Ton cercle est visible', ring: left, danger: true);
      final c = r.circle;
      if (c == null) return header('Cercle indisponible', ring: left);
      return header('Il est dans ce cercle', ring: left, detail: '${(c.radiusM * 2).round()} m de diamètre', danger: true);
    }
    final next = r.nextRevealAt;
    if (next != null) {
      if (widget.isFugitive && _revealImminent) {
        return header('Ton cercle apparaît dans',
            value: '${_secondsTo(next)} s',
            detail: 'Les chasseurs verront une zone qui te contient, pas ta position exacte.',
            danger: true);
      }
      if (r.phase == 'headstart') return header('La chasse commence dans', value: _countdown(next));
      return header(widget.isFugitive ? 'Ton prochain cercle dans' : 'Prochaine apparition dans', value: _countdown(next));
    }
    if (r.huntEndsAt != null) return header('Dernière ligne droite', value: _countdown(r.huntEndsAt!));
    return header('Plus aucune apparition prévue');
  }

  Widget _footer(Reveal? r) {
    final blocked = _access != null && _access != LocationAccess.granted;
    final String message;
    if (blocked) {
      message = _access == LocationAccess.serviceOff
          ? 'Active la localisation du téléphone pour jouer.'
          : 'La position est indispensable pour jouer.';
    } else {
      message = _hint(r);
    }
    return GameFooter(
      message: message,
      error: _error,
      // Ce que le serveur applique vraiment : repère des Cloud Functions pas à jour (builds de test).
      debugInfo: !kDebugMode || uiPreview || r == null
          ? null
          : r.revealEveryMin == null || r.huntEndsAt == null
              ? 'Serveur pas à jour : redéploie les Cloud Functions.'
              : 'Serveur : cercle toutes les ${r.revealEveryMin} min, chasse de ${r.huntMin} min',
      actionLabel: !blocked
          ? null
          : _access == LocationAccess.denied
              ? 'Autoriser la position'
              : 'Ouvrir les réglages',
      onAction: () async {
        if (_access == LocationAccess.deniedForever || _access == LocationAccess.serviceOff) {
          await _location.openSettings();
        }
        await _startGps();
      },
    );
  }

  String _hint(Reveal? r) {
    if (r == null) return 'La partie est lancée.';
    if (_revealing) {
      if (widget.isFugitive) return 'Change de direction dès que le cercle a disparu.';
      if (r.circle != null) return 'Mémorise la zone, elle va disparaître.';
      return r.reason == 'stale-position'
          ? "Le fugitif n'a pas envoyé sa position depuis plus de 3 min (appli en arrière-plan, écran verrouillé ou GPS coupé ?)."
          : "Le fugitif n'a encore envoyé aucune position.";
    }
    if (r.phase == 'headstart') {
      return widget.isFugitive
          ? 'Éloigne-toi. Le premier cercle apparaîtra dès le début de la chasse.'
          : "Le fugitif prend de l'avance. Reste au point de départ.";
    }
    if (r.nextRevealAt == null) return 'Le cercle ne réapparaîtra plus avant la fin.';
    return widget.isFugitive
        ? 'Les chasseurs ne voient pas ton cercle en ce moment.'
        : 'Le cercle restera visible 30 secondes.';
  }
}
