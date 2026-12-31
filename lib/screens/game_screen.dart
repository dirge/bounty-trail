import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../game_result.dart';
import '../services/battery_service.dart';
import '../services/game_service.dart';
import '../services/location_service.dart';
import '../services/preview_services.dart' show uiPreview;
import '../services/vibration_service.dart';
import '../theme.dart';
import '../widgets/clue_panel.dart';
import '../widgets/distress_panel.dart';
import '../widgets/game_panels.dart';
import '../widgets/hunt_map.dart';
import '../widgets/location_disclosure.dart';
import '../widgets/power_panel.dart';

/// Partie en cours : envoie ma position et, pour un chasseur, affiche le cercle
/// du fugitif pendant les apparitions (durée et intervalle réglés à la création, règles v0.11 §5).
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.service, required this.code, required this.isFugitive, this.location, this.vibration = const VibrationService(), this.battery = const BatteryService()});

  final GameService service;
  final String code;
  final bool isFugitive;
  final LocationService? location;
  final VibrationService vibration;
  final BatteryService battery;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final LocationService _location = widget.location ?? widget.service.locationOverride ?? LocationService();
  StreamSubscription<dynamic>? _gps;
  bool _gpsFailed = false; // le suivi a signalé une erreur et n'a plus donné de position depuis
  bool _checking = false;
  Timer? _watchdog;
  Timer? _poll;
  Timer? _tick;
  LocationAccess? _access;
  Timer? _heartbeat;
  Reveal? _reveal;
  LatLng? _me;
  double _lastAccuracy = 0;
  int? _batteryLevel; // relevé au fil des contrôles, joint à chaque position
  bool _signalWasLost = false; // fugitif : alerte à donner au retour de la connexion
  DateTime? _lastSent;
  // Décalage entre l'horloge du serveur et celle du téléphone (les 30 s d'apparition
  // sont trop courtes pour tolérer une horloge qui avance ou retarde).
  Duration _skew = Duration.zero;
  String? _error;
  DateTime? _warnedFor; // apparition pour laquelle le fugitif a déjà été prévenu
  StreamSubscription<Game?>? _gameSub;
  GameZone? _zone;
  bool _showClues = false;
  bool _clueBusy = false;
  String? _clueError;
  ClueShop? _bought; // réponse du dernier achat, en attendant le prochain sondage
  DateTime? _hiddenClue; // indice que le chasseur a masqué
  DateTime? _spiedAt; // fugitif : dernier achat d'indice signalé
  bool _showPowers = false;
  bool _powerBusy = false;
  String? _powerError;
  FugitivePowers? _used; // réponse de la dernière capacité, en attendant le prochain sondage
  DateTime? _leftZoneAt; // fugitif : sortie constatée par ce téléphone
  CaptureRequest? _capture; // dernière demande de capture écrite par le serveur
  DateTime? _captureSettled; // demande dont on a déjà demandé le dénouement au serveur
  bool _captureBusy = false;
  String? _captureError;
  StreamSubscription<List<DistressAlert>>? _alertSub;
  List<DistressAlert> _alerts = const [];
  bool _distressBusy = false;
  bool _overSeen = false; // fin de partie déjà vue dans Firestore

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkTracking();
    // Sans attendre ni bloquer la partie si les notifications sont indisponibles.
    unawaited(widget.service.registerForAlerts(widget.code).catchError((Object _) {}));
    // La partie porte la demande de capture : le fugitif a 10 s pour y répondre, on n'attend pas le sondage.
    _gameSub = widget.service.watchGame(widget.code).listen((g) {
      if (!mounted) return;
      final c = g?.capture;
      if (c != null && c.pending && widget.isFugitive && _capture?.expiresAt != c.expiresAt) widget.vibration.warning();
      setState(() {
        _capture = c;
        _zone = g?.zone;
      });
      // Partie arrêtée (alerte, abandon…) : on n'attend pas le prochain sondage.
      if (g?.status == 'over' && !_overSeen) {
        _overSeen = true;
        if (_reveal != null && _reveal!.phase != 'over') _refresh();
      }
    }, onError: (Object _) {});
    _watchdog = Timer.periodic(const Duration(seconds: 5), (_) => _checkTracking());
    _refresh();
    // Le GPS ne signale pas un joueur immobile : on renvoie sa position toutes les 30 s,
    // sinon le serveur la juge trop ancienne et ne peut pas fabriquer le cercle.
    _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
      final me = _me;
      final sent = _lastSent;
      // GPS coupé : on ne fait pas passer une vieille position pour une position actuelle.
      if (_access != LocationAccess.granted) return;
      if (me != null && (sent == null || DateTime.now().difference(sent) > const Duration(seconds: 25))) {
        _send(me.latitude, me.longitude, _lastAccuracy);
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _warnFugitive();
      _watchZone();
      _settleCapture();
      setState(() {});
    });
  }

  /// Demande en cours, tant que la fenêtre de réponse (horloge du serveur) n'est pas écoulée.
  CaptureRequest? get _pendingCapture {
    final c = _capture;
    return c != null && c.pending && _now.isBefore(c.expiresAt) && _reveal?.phase != 'over' ? c : null;
  }

  /// Fenêtre écoulée sans réponse : le serveur valide la capture quand on l'interroge.
  void _settleCapture() {
    final c = _capture;
    if (c == null || !c.pending || _captureSettled == c.expiresAt) return;
    if (_now.isBefore(c.expiresAt.add(const Duration(milliseconds: 500)))) return;
    _captureSettled = c.expiresAt;
    _refresh();
  }

  Future<void> _requestCapture() async {
    setState(() {
      _captureBusy = true;
      _captureError = null;
    });
    try {
      await widget.service.requestCapture(widget.code);
    } on GameException catch (e) {
      if (mounted) setState(() => _captureError = e.message);
    } catch (_) {
      if (mounted) setState(() => _captureError = 'Connexion perdue, réessaie.');
    } finally {
      if (mounted) setState(() => _captureBusy = false);
    }
  }

  Future<void> _answerCapture(bool accept) async {
    setState(() => _captureBusy = true);
    try {
      await widget.service.answerCapture(widget.code, accept: accept);
      if (accept) _refresh(); // la partie est terminée : on le constate tout de suite
    } on GameException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Connexion perdue, réessaie.');
    } finally {
      if (mounted) setState(() => _captureBusy = false);
    }
  }

  /// Contrôle régulier du suivi : le relance s'il s'est arrêté et signale un GPS coupé.
  /// Ne demande rien au joueur ; permissions et réglages sont vus dans la salle d'attente.
  Future<void> _checkTracking() async {
    if (_checking || _reveal?.phase == 'over') return;
    _checking = true;
    // Sans attendre : la position part avec le dernier niveau connu.
    unawaited(widget.battery.level().then((v) => _batteryLevel = v ?? _batteryLevel));
    try {
      final access = await _location.checkAccess();
      if (!mounted || _reveal?.phase == 'over') return;
      if (access != _access) setState(() => _access = access);
      // Android interdit de lancer un suivi depuis l'arrière-plan : la relance attend le retour à l'écran.
      final visible = (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) == AppLifecycleState.resumed;
      if (access != LocationAccess.granted || !visible || (_gps != null && !_gpsFailed)) return;
      final old = _gps;
      _gps = null;
      await old?.cancel();
      if (!mounted || _reveal?.phase == 'over') return;
      _gpsFailed = false;
      _gps = _location.positions().listen(
        (p) {
          _gpsFailed = false;
          if (mounted) {
            setState(() {
              _me = LatLng(p.latitude, p.longitude);
              _lastAccuracy = p.accuracy;
            });
          }
          _send(p.latitude, p.longitude, p.accuracy);
        },
        // On garde l'abonnement : Android reprend seul si le GPS est rallumé.
        onError: (Object _) => _gpsFailed = true,
        onDone: () => _gpsFailed = true,
      );
    } catch (_) {
      // Vérification impossible pour l'instant : nouvel essai au prochain contrôle.
    } finally {
      _checking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || _reveal?.phase == 'over') return;
    // Les minuteries ont pu être suspendues écran verrouillé : on se remet à jour tout de suite.
    _checkTracking();
    _refresh();
  }

  Future<void> _send(double lat, double lng, double accuracy) async {
    _lastSent = DateTime.now();
    try {
      await widget.service.sendPosition(widget.code, lat, lng, accuracy, battery: _batteryLevel);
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
      if (r.zoneCircle != null && _reveal?.zoneCircle == null) widget.vibration.reveal();
      // Nouvelle coupure, en cours ou déjà refermée : le fugitif en est averti dès qu'il la voit.
      if (widget.isFugitive && r.signalLostMs > (_reveal?.signalLostMs ?? 0) && !_signalWasLost) widget.vibration.warning();
      _signalWasLost = r.signalLostSince != null;
      if (widget.isFugitive && r.cluesBought > (_reveal?.cluesBought ?? r.cluesBought)) {
        _spiedAt = _now;
        widget.vibration.warning();
      }
      _bought = null;
      _used = null;
      setState(() {
        _reveal = r;
        _error = null;
      });
      final now = _now;
      final target = r.circle != null ? r.revealEndsAt : r.nextRevealAt;
      if (target != null) wait = target.difference(now) + const Duration(milliseconds: 500);
      if (r.reason == 'no-position' || r.reason == 'stale-position') wait = const Duration(seconds: 3);
      // Une coupure du signal peut survenir à tout moment : interrogation toutes les 30 s au plus.
      if (wait > const Duration(seconds: 30)) wait = const Duration(seconds: 30);
      if (r.phase == 'over') {
        // Fin de partie : on arrête le suivi (et donc le service de premier plan et sa notification).
        _stopTracking();
        if (r.result?.cause == 'distress') {
          // La partie reste mémorisée : si Android ferme l'appli, on revient à l'alerte.
          _watchAlerts();
        } else {
          widget.service.session.clearGame();
        }
        return;
      }
    } on GameException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      // Toute autre erreur (réseau coupé écran verrouillé…) ne doit pas arrêter les interrogations.
      if (!mounted) return;
      setState(() => _error = 'Connexion perdue, nouvel essai…');
    }
    if (wait < const Duration(seconds: 1)) wait = const Duration(seconds: 1);
    _poll?.cancel(); // deux appels ont pu se croiser (retour à l'écran)
    _poll = Timer(wait, _refresh);
  }

  void _watchAlerts() {
    _alertSub ??= widget.service.watchAlerts(widget.code).listen((alerts) {
      if (!mounted) return;
      if (alerts.any((a) => a.uid != widget.service.currentUid && !_alerts.any((b) => b.uid == a.uid))) {
        widget.vibration.warning();
      }
      setState(() => _alerts = alerts);
    }, onError: (Object _) {
      if (mounted) setState(() => _error = 'Position indisponible : appelle les autres joueurs.');
    });
  }

  /// Bouton d'alerte : aucune confirmation après l'appui long, chaque seconde compte.
  Future<void> _distress() async {
    if (_distressBusy) return;
    widget.vibration.warning();
    setState(() => _distressBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // La position la plus fraîche possible avant que le serveur arrête la partie.
      final me = _me;
      if (me != null && _access == LocationAccess.granted) {
        await _send(me.latitude, me.longitude, _lastAccuracy).timeout(const Duration(seconds: 3), onTimeout: () {});
      }
      await widget.service.distress(widget.code).timeout(const Duration(seconds: 15));
      if (mounted) await _refresh();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(
        duration: Duration(seconds: 15),
        content: Text('Alerte non envoyée. Appelle les autres joueurs, ou le 112 en cas d’urgence.'),
      ));
    } finally {
      if (mounted) setState(() => _distressBusy = false);
    }
  }

  void _stopTracking() {
    _watchdog?.cancel();
    _gps?.cancel();
    _gps = null;
    _heartbeat?.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTracking();
    _poll?.cancel();
    _tick?.cancel();
    _heartbeat?.cancel();
    _gameSub?.cancel();
    _alertSub?.cancel();
    super.dispose();
  }

  /// Vrai pendant les 10 s qui précèdent une apparition (règles v0.4 §5).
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

  ClueShop? get _shop => _bought ?? _reveal?.shop;

  /// Le dernier indice acheté, sauf s'il est masqué ou périmé.
  Clue? get _clue {
    final c = _shop?.clues.lastOrNull;
    if (c == null || c.at == _hiddenClue || (c.expiresAt != null && !_now.isBefore(c.expiresAt!))) return null;
    return c;
  }

  Future<void> _buyClue(ClueType type) async {
    setState(() {
      _clueBusy = true;
      _clueError = null;
    });
    try {
      final shop = await widget.service.buyClue(widget.code, type);
      if (!mounted) return;
      setState(() {
        _bought = shop;
        _showClues = false; // on montre l'indice sur la carte
      });
    } on GameException catch (e) {
      if (mounted) setState(() => _clueError = e.message);
    } catch (_) {
      if (mounted) setState(() => _clueError = 'Connexion perdue, réessaie.');
    } finally {
      if (mounted) setState(() => _clueBusy = false);
    }
  }

  FugitivePowers? get _powers => _used ?? _reveal?.powers;

  Future<void> _usePower(Power power) async {
    final decoy = power == Power.decoy;
    final confirmed = await _confirm(
      decoy ? 'Poser un leurre ?' : 'Brouiller la prochaine apparition ?',
      decoy ? 'Le prochain indice acheté par un chasseur sera faux.' : 'Les chasseurs reverront ton ancien cercle, agrandi.',
      decoy ? 'Poser' : 'Brouiller',
      cancel: 'Annuler',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _powerBusy = true;
      _powerError = null;
    });
    try {
      final left = await widget.service.usePower(widget.code, power);
      if (mounted) setState(() => _used = left);
    } on GameException catch (e) {
      if (mounted) setState(() => _powerError = e.message);
    } catch (_) {
      if (mounted) setState(() => _powerError = 'Connexion perdue, réessaie.');
    } finally {
      if (mounted) setState(() => _powerBusy = false);
    }
  }

  String _clueSummary(Clue c) => switch (c.type) {
        ClueType.direction => c.direction == 'immobile'
            ? 'Il n’a presque pas bougé depuis 5 min'
            : 'Il se dirigeait vers ${const {'est', 'ouest'}.contains(c.direction) ? 'l’' : 'le '}${c.direction}',
        ClueType.hotZone => 'Il est dans la moitié ${c.half}',
        ClueType.close => 'Il est dans ce cercle serré',
      };

  Widget _clueCard(Clue c) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(children: [
            Expanded(child: Text('${_clueSummary(c)} (${_clock(c.at)})')),
            IconButton(
              tooltip: 'Masquer l’indice',
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _hiddenClue = c.at),
            ),
          ]),
        ),
      );

  /// Ce téléphone sait-il où il est ? Sinon, seul le serveur peut dire si je suis dehors.
  bool get _located => _me != null && _zone != null && _access == LocationAccess.granted;

  /// Le fugitif est averti dès que son GPS le place hors zone, sans attendre le serveur.
  void _watchZone() {
    if (!widget.isFugitive || !_located || _reveal?.phase == 'over') return;
    final outside = _zone!.excludes(_me!, _lastAccuracy);
    if (outside == (_leftZoneAt != null)) return;
    _leftZoneAt = outside ? _now : null;
    if (outside) widget.vibration.warning();
    // Le temps que la position parte, puis on redemande au serveur où l'on en est.
    _poll?.cancel();
    _poll = Timer(const Duration(seconds: 2), _refresh);
  }

  /// Début de la sortie de zone à afficher, ou null. Le serveur donne l'heure qui fait foi ;
  /// le fugitif, lui, voit son retour sans l'attendre.
  DateTime? _outSince(Reveal r) {
    if (!widget.isFugitive || !_located) return r.outOfZoneSince;
    return _leftZoneAt == null ? null : (r.outOfZoneSince ?? _leftZoneAt);
  }

  /// Sortie de zone (règles v0.6 §9) : 60 s pour revenir, puis cercle affiché et prime en baisse.
  Widget _outHeader(Reveal r, DateTime since) {
    final out = _now.difference(since);
    final left = 60 - out.inSeconds;
    final grace = widget.isFugitive && left > 0;
    return GameHeader(
      isFugitive: widget.isFugitive,
      title: widget.isFugitive ? 'Tu es hors de la zone' : 'Fugitif hors zone',
      value: grace ? null : _minSec(out),
      ringSeconds: grace ? left : null,
      ringTotal: 60,
      detail: !widget.isFugitive
          ? 'Son cercle reste affiché jusqu’à son retour.'
          : grace
              ? 'Reviens avant la fin du compte à rebours.'
              : 'Reviens : ton cercle est affiché et la prime baisse.',
      trailing: 'Prime ${r.prizePct} %',
      danger: true,
    );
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
        body: r?.phase == 'over' && r!.result?.cause == 'distress'
            ? DistressPanel(
                alerts: _alerts,
                myUid: widget.service.currentUid,
                me: _me,
                meColor: AppColors.role(isFugitive: widget.isFugitive),
                error: _error,
                busy: _distressBusy,
                // Un second joueur peut avoir besoin d'aide après la première alerte.
                onDistress: _alerts.any((a) => a.uid == widget.service.currentUid) ? null : _distress,
                onExit: () {
                  widget.service.session.clearGame();
                  Navigator.of(context).maybePop();
                },
              )
            : r?.phase == 'over'
            ? GameOverPanel(
                isFugitive: widget.isFugitive,
                result: r!.result ?? GameResult.timeUp,
                myUid: widget.service.currentUid,
                huntMin: r.huntMin,
                onExit: () => Navigator.of(context).maybePop(),
              )
            : Column(children: [
                _header(r),
                Expanded(
                  child: Stack(fit: StackFit.expand, children: [
                    HuntMap(
                      me: _me,
                      zone: _zone,
                      clue: widget.isFugitive ? null : _clue,
                      circle: widget.isFugitive ? null : (_revealing ? r?.circle : r?.lastKnown ?? r?.zoneCircle),
                      meColor: AppColors.role(isFugitive: widget.isFugitive),
                    ),
                    // Sur la carte pour ne pas prendre de hauteur ; masqué pendant qu'il faut répondre à une capture.
                    if (r != null && !(widget.isFugitive && _pendingCapture != null))
                      Positioned(top: 8, right: 8, child: _quitButton()),
                    // Toujours accessible, même sans réponse du serveur.
                    Positioned(top: 8, left: 8, child: DistressButton(busy: _distressBusy, onTrigger: _distress)),
                    if (widget.isFugitive && _powers != null && _pendingCapture == null && !_showPowers)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: AppColors.fugitive, foregroundColor: AppColors.background),
                          onPressed: () => setState(() {
                            _showPowers = true;
                            _powerError = null;
                          }),
                          child: const Text('Capacités'),
                        ),
                      ),
                    if (widget.isFugitive && _powers != null && _pendingCapture == null && _showPowers)
                      Positioned.fill(
                        top: 72,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: PowerPanel(
                            powers: _powers!,
                            now: _now,
                            busy: _powerBusy,
                            error: _powerError,
                            onUse: _usePower,
                            onClose: () => setState(() => _showPowers = false),
                          ),
                        ),
                      ),
                    if (!widget.isFugitive && _clue != null && !_showClues)
                      Positioned(left: 8, right: 8, bottom: 72, child: _clueCard(_clue!)),
                    if (!widget.isFugitive && _shop != null && !_showClues)
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: FilledButton(
                          onPressed: () => setState(() {
                            _showClues = true;
                            _clueError = null;
                          }),
                          child: Text('Indices · ${_shop!.points} pts'),
                        ),
                      ),
                    if (!widget.isFugitive && _shop != null && _showClues)
                      Positioned.fill(
                        top: 72,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: CluePanel(
                            shop: _shop!,
                            now: _now,
                            busy: _clueBusy,
                            error: _clueError,
                            blocked: r?.signalLostSince != null ? 'Signal perdu : aucun indice pour le moment.' : null,
                            onBuy: _buyClue,
                            onClose: () => setState(() => _showClues = false),
                          ),
                        ),
                      ),
                  ]),
                ),
                if (r != null) _captureBar(),
                // Le fugitif qui doit répondre n'a de place que pour la demande.
                if (!(widget.isFugitive && _pendingCapture != null)) _footer(r),
              ]),
      ),
    );
  }

  Widget _captureBar() {
    final pending = _pendingCapture;
    final c = _capture;
    final myUid = widget.service.currentUid;
    return CaptureBar(
      isFugitive: widget.isFugitive,
      pending: pending,
      secondsLeft: pending == null ? 0 : _secondsTo(pending.expiresAt),
      mine: pending != null && pending.hunterUid == myUid,
      declined: c != null && c.state == 'declined' && c.hunterUid == myUid,
      busy: _captureBusy,
      safeBottom: widget.isFugitive && pending != null, // le bandeau du bas est alors masqué
      error: _captureError,
      onRequest: _requestCapture,
      onAnswer: _answerCapture,
    );
  }

  /// Apparition en cours. Jugé à l'heure du serveur : le cercle s'efface à temps même sans réseau.
  bool get _revealing {
    final end = _reveal?.revealEndsAt;
    return end != null && _now.isBefore(end);
  }

  /// « 3:05 » pour une durée.
  String _minSec(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  String _clock(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Signal du fugitif perdu (règles v0.6 §9) : aucun indice, puis la dernière position connue.
  Widget _lostHeader(Reveal r) {
    final last = r.lastKnownAt;
    return GameHeader(
      isFugitive: widget.isFugitive,
      title: widget.isFugitive ? 'Ton signal est perdu' : 'Signal du fugitif perdu',
      value: _minSec(_now.difference(r.signalLostSince!)),
      detail: widget.isFugitive
          ? 'Vérifie ton GPS et ton réseau. Disqualification à 5 min cumulées.'
          : last == null
              ? 'Aucune position pour le moment.'
              : 'Dernière position connue à ${_clock(last)}.',
      trailing: 'Prime ${r.prizePct} %',
      danger: widget.isFugitive,
    );
  }

  Widget _header(Reveal? r) {
    GameHeader header(String title, {String? value, int? ring, int? ringTotal, String? detail, bool danger = false}) => GameHeader(
          isFugitive: widget.isFugitive,
          title: title,
          value: value,
          ringSeconds: ring,
          ringTotal: ringTotal ?? r?.revealSec ?? defaultRevealSec,
          detail: detail,
          danger: danger,
          trailing: r?.phase == 'hunt' && r?.huntEndsAt != null
              ? [if (r!.prizePct < 100) 'Prime ${r.prizePct} %', 'Fin dans ${_countdown(r.huntEndsAt!)}'].join(' · ')
              : null,
        );

    if (r == null) return header('Connexion au serveur du jeu…');
    final capture = _pendingCapture;
    if (widget.isFugitive && capture != null) {
      return header('${capture.hunterName} est sur toi', ring: _secondsTo(capture.expiresAt), ringTotal: 10, danger: true);
    }
    if (r.signalLostSince != null) return _lostHeader(r);
    final since = _outSince(r);
    if (since != null) return _outHeader(r, since);
    if (_revealing) {
      final left = _secondsTo(r.revealEndsAt!);
      if (widget.isFugitive) {
        return r.jammed
            ? header('Signal brouillé', ring: left, detail: 'Les chasseurs voient ton ancien cercle.')
            : header('Ton cercle est visible', ring: left, danger: true);
      }
      final c = r.circle;
      if (c == null) return header('Cercle indisponible', ring: left);
      if (r.jammed) return header('Signal brouillé', ring: left, detail: 'Ancienne position, cercle agrandi.', danger: true);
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
      return header(widget.isFugitive ? 'Ton prochain cercle dans' : 'Prochaine apparition dans', value: _countdown(next));
    }
    if (r.huntEndsAt != null) return header('Dernière ligne droite', value: _countdown(r.huntEndsAt!));
    return header('Plus aucune apparition prévue');
  }

  Future<bool> _confirm(String title, String message, String action, {String cancel = 'Rester'}) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(cancel)),
            TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  /// Abandon du fugitif : deux confirmations (règles v0.6 §9).
  Future<void> _abandon() async {
    if (!await _confirm('Abandonner la partie ?', 'Tu perds et les chasseurs se partagent la prime.', 'Abandonner')) return;
    if (!mounted) return;
    if (!await _confirm('Confirmer l’abandon', 'La partie se termine pour tout le monde. C’est définitif.', 'Confirmer')) return;
    if (!mounted || _reveal?.phase == 'over') return;
    try {
      await widget.service.abandon(widget.code);
      if (mounted) await _refresh();
    } on GameException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Connexion perdue, réessaie.');
    }
  }

  /// Un chasseur quitte la partie, qui continue sans lui (règles v0.6 §9).
  Future<void> _quit() async {
    if (!await _confirm('Quitter la partie ?', 'La partie continue sans toi et tu ne pourras pas la rejoindre.', 'Quitter')) return;
    if (!mounted || _reveal?.phase == 'over') return;
    final navigator = Navigator.of(context);
    _stopTracking();
    await widget.service.session.clearGame();
    // Sans attendre : hors réseau, Firestore envoie la suppression au retour de la connexion.
    unawaited(widget.service.leave(widget.code).catchError((Object _) {}));
    navigator.maybePop();
  }

  /// Discret et toujours confirmé : abandon du fugitif, ou départ d'un chasseur.
  Widget _quitButton() => TextButton(
        onPressed: widget.isFugitive ? _abandon : _quit,
        style: TextButton.styleFrom(backgroundColor: AppColors.surface, foregroundColor: AppColors.muted),
        child: Text(widget.isFugitive ? 'Abandonner' : 'Quitter la partie'),
      );

  Widget _footer(Reveal? r) {
    final access = _access;
    final blocked = access != null && access != LocationAccess.granted;
    return GameFooter(
      message: blocked ? access.message : _hint(r),
      error: _error ?? _spyNote() ?? _signalNote(r) ?? _zoneNote(r),
      // Ce que le serveur applique vraiment : repère des Cloud Functions pas à jour (builds de test).
      debugInfo: !kDebugMode || uiPreview || r == null
          ? null
          : r.revealEveryMin == null || r.huntEndsAt == null
              ? 'Serveur pas à jour : redéploie les Cloud Functions.'
              : 'Serveur : cercle toutes les ${r.revealEveryMin} min, chasse de ${r.huntMin} min',
      actionLabel: blocked ? access.actionLabel : null,
      onAction: () async {
        if (access != LocationAccess.serviceOff && !await showLocationDisclosure(context)) return;
        await _location.fix(access!);
        await _checkTracking();
      },
    );
  }

  /// Le fugitif garde sous les yeux le temps de coupure déjà consommé.
  String? _signalNote(Reveal? r) {
    if (r == null || !widget.isFugitive || r.signalLostMs == 0) return null;
    return 'Signal perdu au total : ${_minSec(Duration(milliseconds: r.signalLostMs))} sur 5:00. Prime ${r.prizePct} %.';
  }

  /// Affiché 20 secondes après l'achat d'un indice.
  String? _spyNote() {
    final at = _spiedAt;
    return at != null && _now.difference(at) < const Duration(seconds: 20) ? 'Un chasseur vient d’acheter un indice sur toi.' : null;
  }

  /// Le fugitif garde aussi sous les yeux le temps passé hors zone.
  String? _zoneNote(Reveal? r) {
    if (r == null || !widget.isFugitive || r.outOfZoneMs == 0) return null;
    return 'Hors zone au total : ${_minSec(Duration(milliseconds: r.outOfZoneMs))} sur 5:00. Prime ${r.prizePct} %.';
  }

  String _hint(Reveal? r) {
    if (r == null) return 'La partie est lancée.';
    if (r.signalLostSince != null) {
      if (widget.isFugitive) return 'Les chasseurs savent que ton signal est perdu.';
      return r.lastKnown == null ? 'Ni position ni indice pour le moment.' : 'La zone est figée : il a pu bouger depuis.';
    }
    if (_outSince(r) != null) {
      return widget.isFugitive ? 'Disqualification à 5 min cumulées hors zone.' : 'La zone rouge contient le fugitif.';
    }
    if (_revealing) {
      if (widget.isFugitive) return 'Change de direction dès que le cercle a disparu.';
      if (r.jammed) return 'Il n’est peut-être plus là.';
      if (r.circle != null) return 'Mémorise la zone, elle va disparaître.';
      return r.reason == 'stale-position'
          ? "Le fugitif n'a pas envoyé sa position depuis plus de 3 min (appli en arrière-plan, écran verrouillé ou GPS coupé ?)."
          : "Le fugitif n'a encore envoyé aucune position.";
    }
    if (r.nextRevealAt == null) return 'Le cercle ne réapparaîtra plus avant la fin.';
    return widget.isFugitive
        ? 'Les chasseurs ne voient pas ton cercle en ce moment.'
        : 'Le cercle restera visible ${r.revealSec ?? defaultRevealSec} secondes.';
  }
}
