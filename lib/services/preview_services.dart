import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../game_result.dart';
import '../profile.dart';
import 'address_service.dart';
import 'game_service.dart';
import 'location_service.dart';
import 'session_store.dart';

/// Mode « aperçu de l'interface » (`--dart-define=UI_PREVIEW=true`) : aucun appel à Firebase
/// ni au GPS, tout est factice. Sert à voir l'UI dans Chrome ; l'appli Android ne l'active jamais.
const uiPreview = bool.fromEnvironment('UI_PREVIEW');

const _myUid = 'me';
const _center = (48.8566, 2.3522); // Paris

class PreviewGameService extends GameService {
  String _code = 'DEMO';
  String _status = 'lobby';
  String? _fugitive;
  GameZone? _zone;
  String _phase = 'hunt';
  GameResult? _result;
  CaptureRequest? _capture;
  DateTime _startedAt = DateTime.now();
  final _changes = StreamController<void>.broadcast();
  final _players = <Player>[
    Player(uid: _myUid, name: 'Toi'),
    Player(uid: 'alice', name: 'Alice', color: 1, avatar: 2, gpsReady: true),
    Player(uid: 'bob', name: 'Bob', color: 2, avatar: 4, gpsReady: true),
  ];

  @override
  LocationService? get locationOverride => PreviewLocationService();

  @override
  AddressService get addresses => PreviewAddressService();

  @override
  final SessionStore session = MemorySessionStore();

  @override
  String? get currentUid => _myUid;

  Account? account = const Account(name: 'Toi'); // null : pour voir l'écran de connexion

  @override
  Future<Account?> restoreAccount() async => account;

  @override
  Future<Account> signIn() async => account = const Account(name: 'Toi');

  @override
  Future<void> signOut() async => account = null;

  @override
  Future<void> deleteAccount() async => account = null;

  @override
  Future<String> ensureSignedIn() async => _myUid;

  @override
  Future<void> saveProfile(PlayerProfile profile) async {}

  Player _me(PlayerProfile p) => Player(uid: _myUid, name: p.name, color: p.color, avatar: p.avatar, photo: p.photo);

  @override
  Future<String> createGame(PlayerProfile profile, [GameSettings settings = const GameSettings()]) async {
    _players[0] = _me(profile);
    _status = 'lobby';
    _fugitive = null;
    _zone = null;
    return _code;
  }

  @override
  Future<void> joinGame(String rawCode, PlayerProfile profile) async {
    _code = GameService.normalizeCode(rawCode);
    _players[0] = _me(profile);
    _status = 'lobby';
  }

  Game _game() => Game(code: _code, hostUid: _myUid, fugitiveUid: _fugitive, status: _status, capture: _capture, zone: _zone);

  Stream<T> _live<T>(T Function() read) async* {
    yield read();
    await for (final _ in _changes.stream) {
      yield read();
    }
  }

  @override
  Stream<Game?> watchGame(String code) => _live<Game?>(_game);

  @override
  Stream<List<Player>> watchPlayers(String code) => _live(() => List.of(_players));

  @override
  Future<void> setFugitive(String code, String? uid) async {
    _fugitive = uid;
    _changes.add(null);
  }

  @override
  Future<void> setZone(String code, GameZone zone) async {
    _zone = zone;
    _changes.add(null);
  }

  @override
  Future<void> setGpsReady(String code, bool ready) async {
    _players[0] = Player(uid: _myUid, name: _players[0].name, gpsReady: ready);
    _changes.add(null);
  }

  /// Pour les captures d'écran et les tests : fait comme si la chasse avait commencé il y a
  /// [elapsed] (cercle visible à partir de 30 s), dans la phase [phase].
  void jumpTo(Duration elapsed, {String phase = 'hunt', GameResult? result}) {
    _startedAt = DateTime.now().subtract(elapsed);
    _phase = phase;
    _result = phase == 'over' ? result ?? GameResult.timeUp : null;
  }

  @override
  Future<void> startGame(String code) async {
    _status = 'running';
    _phase = 'hunt';
    _result = null;
    _startedAt = DateTime.now();
    _changes.add(null);
  }

  final _bought = <ClueType, Clue>{};
  int _spent = 0;

  ClueShop _shop() => ClueShop(
        points: 90 - _spent,
        costs: const {ClueType.direction: 15, ClueType.hotZone: 25, ClueType.close: 40},
        readyAt: {for (final t in ClueType.values) t: DateTime(0)},
        clues: _bought.values.where((c) => c.expiresAt == null || c.expiresAt!.isAfter(DateTime.now())).toList(),
      );

  @override
  Future<ClueShop> buyClue(String code, ClueType type) async {
    final now = DateTime.now();
    final circle = Circle(lat: _center.$1 + 0.002, lng: _center.$2 + 0.003, radiusM: type == ClueType.close ? 30 : 150);
    _spent += _shop().costs[type]!;
    _bought.remove(type);
    _bought[type] = Clue(
      type: type,
      at: now,
      direction: type == ClueType.direction ? 'nord-est' : null,
      half: type == ClueType.hotZone ? 'nord' : null,
      circle: type == ClueType.direction ? null : circle,
      expiresAt: type == ClueType.close ? now.add(const Duration(seconds: 10)) : null,
    );
    return _shop();
  }

  FugitivePowers _powers = const FugitivePowers(decoysLeft: 3, jamsLeft: 2);

  @override
  Future<FugitivePowers> usePower(String code, Power power) async => _powers = FugitivePowers(
        decoysLeft: _powers.decoysLeft - (power == Power.decoy ? 1 : 0),
        armed: _powers.armed || power == Power.decoy,
        jamsLeft: _powers.jamsLeft - (power == Power.jam ? 1 : 0),
        jamReadyAt: power == Power.jam ? DateTime.now().add(const Duration(minutes: 30)) : _powers.jamReadyAt,
      );

  /// Cycle de 45 s : 30 s d'attente, puis 15 s où le cercle est affiché.
  @override
  Future<Reveal> getReveal(String code) async {
    final now = DateTime.now();
    final t = now.difference(_startedAt).inSeconds % (30 + defaultRevealSec);
    final cycleStart = now.subtract(Duration(seconds: t));
    final showing = t >= 30;
    return Reveal(
      phase: _phase,
      result: _result,
      serverNow: now,
      shop: _fugitive == _myUid ? null : _shop(),
      powers: _fugitive == _myUid ? _powers : null,
      huntMin: defaultHuntMin,
      revealEveryMin: defaultRevealEveryMin,
      revealSec: defaultRevealSec,
      huntEndsAt: _startedAt.add(const Duration(minutes: defaultHuntMin)),
      circle: showing && _fugitive != _myUid ? Circle(lat: _center.$1 + 0.002, lng: _center.$2 + 0.003, radiusM: 150) : null,
      nextRevealAt: showing ? null : cycleStart.add(const Duration(seconds: 30)),
      revealEndsAt: showing ? cycleStart.add(const Duration(seconds: 30 + defaultRevealSec)) : null,
    );
  }

  /// Aperçu : le fugitif factice ne répond pas, la capture est validée au bout de 10 s.
  @override
  Future<void> requestCapture(String code) async {
    _capture = CaptureRequest(state: 'pending', hunterUid: _myUid, hunterName: 'Toi', expiresAt: DateTime.now().add(const Duration(seconds: 10)));
    _changes.add(null);
    Timer(const Duration(seconds: 10), () {
      if (_capture?.pending != true) return;
      _phase = 'over';
      _result = const GameResult(cause: 'capture', winner: 'hunters', prize: 'capturer', capturerUid: _myUid);
    });
  }

  @override
  Future<void> answerCapture(String code, {required bool accept}) async {
    _capture = accept ? null : CaptureRequest(state: 'declined', hunterUid: 'alice', hunterName: 'Alice', expiresAt: DateTime.now());
    if (accept) {
      _phase = 'over';
      _result = const GameResult(cause: 'capture', winner: 'hunters', prize: 'capturer', capturerUid: 'alice');
    }
    _changes.add(null);
  }

  @override
  Future<void> abandon(String code) async {
    _phase = 'over';
    _result = const GameResult(cause: 'abandon', winner: 'hunters', prize: 'hunters');
  }

  final _alerts = <DistressAlert>[];

  @override
  Future<void> registerForAlerts(String code) async {}

  @override
  Future<void> distress(String code) async {
    _alerts.add(DistressAlert(uid: _myUid, name: _players[0].name, at: DateTime.now(), lat: _center.$1, lng: _center.$2, positionAt: DateTime.now()));
    _phase = 'over';
    _result = const GameResult(cause: 'distress', winner: 'none', prize: 'none');
    _changes.add(null);
  }

  @override
  Stream<List<DistressAlert>> watchAlerts(String code) => _live(() => List.of(_alerts));

  @override
  Future<void> sendPosition(String code, double lat, double lng, double accuracy, {int? battery}) async {}

  @override
  Future<void> leave(String code) async {
    _status = 'lobby';
  }
}

class PreviewAddressService extends AddressService {
  @override
  Future<List<AddressMatch>> search(String query) async =>
      [AddressMatch(label: 'Hôtel de Ville, Paris', lat: _center.$1, lng: _center.$2)];
}

class PreviewLocationService extends LocationService {
  @override
  Future<LocationAccess> ensureAccess() async => LocationAccess.granted;

  @override
  Future<LocationAccess> checkAccess() async => LocationAccess.granted;

  @override
  Future<BackgroundStatus> backgroundStatus() async =>
      const BackgroundStatus(always: true, notifications: true, batteryUnrestricted: true);

  @override
  Future<Position> current() async => _position();

  @override
  Stream<Position> positions({Duration every = const Duration(seconds: 10)}) => Stream.value(_position());

  Position _position() => Position(
        latitude: _center.$1,
        longitude: _center.$2,
        timestamp: DateTime.now(),
        accuracy: 10,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );
}
