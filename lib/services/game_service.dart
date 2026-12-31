import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:latlong2/latlong.dart' show Distance, Haversine, LatLng, LengthUnit;

import '../game_result.dart';
import '../profile.dart';
import 'address_service.dart';
import 'location_service.dart';
import 'session_store.dart';

/// Demande de capture d'un chasseur (règles v0.6 §8), écrite par le serveur dans la partie.
class CaptureRequest {
  const CaptureRequest({required this.state, required this.hunterUid, required this.hunterName, required this.expiresAt});

  final String state; // pending | declined
  final String hunterUid;
  final String hunterName;
  final DateTime expiresAt; // fin des 10 s laissées au fugitif pour répondre (horloge du serveur)

  bool get pending => state == 'pending';

  static CaptureRequest? fromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    return CaptureRequest(
      state: m['state'] as String,
      hunterUid: m['hunterUid'] as String,
      hunterName: (m['hunterName'] as String?) ?? '?',
      expiresAt: (m['expiresAt'] as Timestamp).toDate(),
    );
  }
}

/// Zone de jeu (règles v0.6 §10) : un cercle, visible de tous les joueurs.
class GameZone {
  const GameZone({required this.lat, required this.lng, required this.radiusM});

  final double lat;
  final double lng;
  final double radiusM;

  /// Hors zone sans doute possible, compte tenu de la précision du GPS (même règle que
  /// functions/zone.js, qui fait foi pour les pénalités).
  bool excludes(LatLng p, double accuracy) =>
      const Distance(calculator: Haversine()).as(LengthUnit.Meter, LatLng(lat, lng), p) - accuracy > radiusM;

  Map<String, double> toMap() => {'lat': lat, 'lng': lng, 'radiusM': radiusM};

  static GameZone? fromMap(Map<String, dynamic>? m) => m == null
      ? null
      : GameZone(lat: (m['lat'] as num).toDouble(), lng: (m['lng'] as num).toDouble(), radiusM: (m['radiusM'] as num).toDouble());
}

/// Une partie (salle d'attente, puis en cours).
class Game {
  Game({required this.code, required this.hostUid, this.fugitiveUid, required this.status, this.capture, this.zone});

  final String code;
  final String hostUid;
  final String? fugitiveUid;
  final String status;
  final CaptureRequest? capture;
  final GameZone? zone; // null tant que l'organisateur ne l'a pas définie

  factory Game.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Game(
      code: doc.id,
      hostUid: d['hostUid'] as String,
      fugitiveUid: d['fugitiveUid'] as String?,
      status: d['status'] as String,
      capture: CaptureRequest.fromMap(d['capture'] as Map<String, dynamic>?),
      zone: GameZone.fromMap(d['zone'] as Map<String, dynamic>?),
    );
  }
}

/// Cercle approximatif du fugitif, tel que servi par la Cloud Function getReveal.
class Circle {
  Circle({required this.lat, required this.lng, required this.radiusM});

  final double lat;
  final double lng;
  final double radiusM;

  factory Circle.fromMap(Map<Object?, Object?> m) => Circle(
        lat: (m['lat'] as num).toDouble(),
        lng: (m['lng'] as num).toDouble(),
        radiusM: (m['radiusM'] as num).toDouble(),
      );
}

/// Indices achetables (règles v0.7 §6), mêmes identifiants que functions/clues.js.
enum ClueType { direction, hotZone, close }

/// Indice acheté par ce chasseur, calculé par le serveur.
class Clue {
  const Clue({required this.type, required this.at, this.direction, this.half, this.circle, this.expiresAt});

  final ClueType type;
  final DateTime at;
  final String? direction; // « nord-est »… ou « immobile »
  final String? half; // zone chaude : nord | sud | est | ouest
  final Circle? circle;
  final DateTime? expiresAt; // cercle serré : visible 10 secondes

  static Clue fromMap(Map<Object?, Object?> m) => Clue(
        type: ClueType.values.byName(m['type'] as String),
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        direction: m['direction'] as String?,
        half: m['half'] as String?,
        circle: m['circle'] == null ? null : Circle.fromMap(m['circle'] as Map<Object?, Object?>),
        expiresAt: m['expiresAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch((m['expiresAt'] as num).toInt()),
      );
}

/// Points d'un chasseur, prix du moment et indices achetés.
class ClueShop {
  const ClueShop({required this.points, required this.costs, required this.readyAt, this.clues = const []});

  final int points;
  final Map<ClueType, int> costs;
  final Map<ClueType, DateTime> readyAt; // fin du délai avant un nouvel achat
  final List<Clue> clues; // le dernier de chaque type, du plus ancien au plus récent

  static ClueShop fromMap(Map<Object?, Object?> m) {
    final offers = m['offers'] as Map<Object?, Object?>;
    Map<Object?, Object?> offer(ClueType t) => offers[t.name] as Map<Object?, Object?>;
    return ClueShop(
      points: (m['points'] as num).toInt(),
      costs: {for (final t in ClueType.values) t: (offer(t)['cost'] as num).toInt()},
      readyAt: {
        for (final t in ClueType.values) t: DateTime.fromMillisecondsSinceEpoch((offer(t)['readyAt'] as num).toInt()),
      },
      clues: [for (final c in m['clues'] as List<Object?>) Clue.fromMap(c as Map<Object?, Object?>)],
    );
  }
}

/// Capacités du fugitif (règles v0.8 §7), mêmes identifiants que functions/index.js.
enum Power { decoy, jam }

/// Ce qu'il reste au fugitif.
class FugitivePowers {
  const FugitivePowers({required this.decoysLeft, required this.jamsLeft, this.armed = false, this.jamReadyAt});

  final int decoysLeft;
  final bool armed; // un leurre attend le prochain achat
  final int jamsLeft;
  final DateTime? jamReadyAt; // brouillage déjà utilisé dans cette tranche de 30 min

  static FugitivePowers fromMap(Map<Object?, Object?> m) {
    final ready = (m['jamReadyAt'] as num?)?.toInt() ?? 0;
    return FugitivePowers(
      decoysLeft: (m['decoysLeft'] as num).toInt(),
      armed: m['armed'] == true,
      jamsLeft: (m['jamsLeft'] as num).toInt(),
      jamReadyAt: ready == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ready),
    );
  }
}

/// Réponse de getReveal : calendrier des apparitions et, pendant une apparition,
/// le cercle (jamais pour le fugitif).
class Reveal {
  Reveal({required this.phase, this.circle, this.nextRevealAt, this.revealEndsAt, this.huntEndsAt, this.reason, this.serverNow, this.huntMin, this.revealEveryMin, this.revealSec, this.result, this.prizePct = 100, this.signalLostMs = 0, this.signalLostSince, this.lastKnown, this.lastKnownAt, this.outOfZoneSince, this.outOfZoneMs = 0, this.zoneCircle, this.shop, this.cluesBought = 0, this.powers, this.jammed = false});

  final String phase; // hunt | over
  final GameResult? result; // issue de la partie, quand phase == over (null = serveur pas à jour)
  final Circle? circle;
  final DateTime? nextRevealAt;
  final DateTime? revealEndsAt;
  final DateTime? huntEndsAt; // null = serveur pas à jour
  final String? reason; // no-position | stale-position quand le cercle n'a pas pu être fabriqué
  final int? huntMin; // paramètres réellement appliqués par le serveur (null = serveur pas à jour)
  final int? revealEveryMin;
  final int? revealSec; // durée d'une apparition
  final DateTime? serverNow; // horloge du serveur au moment de la réponse
  // Perte de signal du fugitif (règles v0.6 §9).
  final int prizePct; // ce qui reste de la prime après les pénalités
  final int signalLostMs; // cumul sur la partie, coupure en cours comprise
  final DateTime? signalLostSince; // dernière position reçue ; null = signal présent
  final Circle? lastKnown; // figé, chez les chasseurs après 2 minutes de coupure
  final DateTime? lastKnownAt;
  // Sortie de zone du fugitif (§9). Les chasseurs ne la reçoivent qu'après 60 s dehors.
  final DateTime? outOfZoneSince; // début de la sortie en cours
  final int outOfZoneMs; // cumul sur la partie (fugitif seulement)
  final Circle? zoneCircle; // affiché en continu chez les chasseurs
  final ClueShop? shop; // chasseurs ; null = serveur pas à jour
  final int cluesBought; // fugitif : nombre d'indices achetés contre lui
  final FugitivePowers? powers; // fugitif ; null = serveur pas à jour
  final bool jammed; // l'apparition en cours est brouillée

  static DateTime? _ms(Object? v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());

  factory Reveal.fromMap(Map<Object?, Object?> m) {
    final c = m['circle'] as Map<Object?, Object?>?;
    final last = m['lastKnown'] as Map<Object?, Object?>?;
    final cfg = m['config'] as Map<Object?, Object?>?;
    final out = m['zoneCircle'] as Map<Object?, Object?>?;
    return Reveal(
      huntMin: (cfg?['huntMin'] as num?)?.toInt(),
      revealEveryMin: (cfg?['revealEveryMin'] as num?)?.toInt(),
      revealSec: (cfg?['revealSec'] as num?)?.toInt(),
      phase: m['phase'] as String,
      result: m['result'] == null ? null : GameResult.fromMap(m['result'] as Map<Object?, Object?>),
      circle: c == null ? null : Circle.fromMap(c),
      prizePct: (m['prizePct'] as num?)?.toInt() ?? 100,
      signalLostMs: (m['signalLostMs'] as num?)?.toInt() ?? 0,
      signalLostSince: _ms(m['signalLostSince']),
      lastKnown: last == null ? null : Circle.fromMap(last),
      lastKnownAt: _ms(last?['at']),
      outOfZoneSince: _ms(m['outOfZoneSince']),
      outOfZoneMs: (m['outOfZoneMs'] as num?)?.toInt() ?? 0,
      zoneCircle: out == null ? null : Circle.fromMap(out),
      shop: m['shop'] == null ? null : ClueShop.fromMap(m['shop'] as Map<Object?, Object?>),
      cluesBought: (m['cluesBought'] as num?)?.toInt() ?? 0,
      powers: m['powers'] == null ? null : FugitivePowers.fromMap(m['powers'] as Map<Object?, Object?>),
      jammed: m['jammed'] == true,
      nextRevealAt: _ms(m['nextRevealAt']),
      revealEndsAt: _ms(m['revealEndsAt']),
      huntEndsAt: _ms(m['huntEndsAt']),
      reason: m['reason'] as String?,
      serverNow: _ms(m['now']),
    );
  }
}

/// Alerte d'un joueur en difficulté (règles v0.6 §11), écrite par le serveur.
class DistressAlert {
  const DistressAlert({required this.uid, required this.name, required this.at, this.lat, this.lng, this.positionAt});

  final String uid;
  final String name;
  final DateTime at;
  final double? lat; // null : aucune position reçue avant l'alerte
  final double? lng;
  final DateTime? positionAt;

  factory DistressAlert.fromMap(String uid, Map<String, dynamic> m) {
    DateTime? ms(Object? v) => v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());
    return DistressAlert(
      uid: uid,
      name: (m['name'] as String?) ?? '?',
      at: ms(m['atMs'])!,
      lat: (m['lat'] as num?)?.toDouble(),
      lng: (m['lng'] as num?)?.toDouble(),
      positionAt: ms(m['positionAtMs']),
    );
  }
}

/// Compte Google connecté.
class Account {
  const Account({required this.name, this.photo});

  final String name; // déjà ramené à la longueur d'un pseudo
  final String? photo;
}

class Player {
  Player({required this.uid, required this.name, this.color = 0, this.avatar = 0, this.photo, this.gpsReady = false});

  final String uid;
  final String name;
  final int color; // index dans profileColors
  final int avatar; // index dans avatarIcons
  final String? photo;
  final bool gpsReady; // localisation active et autorisée sur son téléphone
}

class GameException implements Exception {
  GameException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Paramètres de partie par défaut et bornes ; mêmes valeurs que
/// functions/schedule.js et firestore.rules, qui font foi côté serveur.
const defaultHuntMin = 90;
const defaultRevealEveryMin = 10;
const defaultLastRevealEveryMin = 3;
const defaultRevealSec = 15;
const defaultDiameter1M = 300; // première moitié de la chasse
const defaultDiameter2M = 200; // seconde moitié
const defaultDiameter3M = 100; // dernier quart d'heure
const huntMinRange = (20, 240);
const revealEveryMinRange = (5, 30);
const lastRevealEveryMinRange = (2, 30);
const revealSecRange = (5, 60);
const diameterMRange = (50, 1000);

/// Réglages choisis à la création d'une partie.
class GameSettings {
  const GameSettings({
    this.huntMin = defaultHuntMin,
    this.revealEveryMin = defaultRevealEveryMin,
    this.lastRevealEveryMin = defaultLastRevealEveryMin,
    this.revealSec = defaultRevealSec,
    this.diameter1M = defaultDiameter1M,
    this.diameter2M = defaultDiameter2M,
    this.diameter3M = defaultDiameter3M,
  });

  final int huntMin;
  final int revealEveryMin;
  final int lastRevealEveryMin;
  final int revealSec;
  final int diameter1M;
  final int diameter2M;
  final int diameter3M;

  Map<String, int> toMap() => {
        'huntMin': huntMin,
        'revealEveryMin': revealEveryMin,
        'lastRevealEveryMin': lastRevealEveryMin,
        'revealSec': revealSec,
        'diameter1M': diameter1M,
        'diameter2M': diameter2M,
        'diameter3M': diameter3M,
      };
}

/// Rayon de la zone de jeu (mètres) ; mêmes bornes que functions/zone.js et firestore.rules.
const defaultZoneRadiusM = 750;
const zoneRadiusRange = (250, 1500);

/// Accès à Firebase : connexion Google, création/jonction de partie, lobby.
/// Les instances Firebase ne sont lues qu'à l'usage, pour faciliter les tests.
class GameService {
  static const maxPlayers = 4;
  // Sans I, O, 0, 1 pour éviter les confusions à l'oral.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ';

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  FirebaseFunctions get _functions => FirebaseFunctions.instanceFor(region: 'europe-west1');
  FirebaseAuth get _auth => FirebaseAuth.instance;

  /// Service de position imposé (mode aperçu de l'UI) ; null = le vrai GPS.
  LocationService? get locationOverride => null;

  /// Recherche d'adresse, pour le centre de la zone de jeu.
  AddressService get addresses => const AddressService();

  /// Partie à reprendre si Android ferme l'appli.
  SessionStore get session => const SessionStore();

  String? get currentUid => _auth.currentUser?.uid;

  static Future<void>? _googleReady;

  Future<void> _google() => _googleReady ??= GoogleSignIn.instance.initialize();

  static Account? _accountOf(User? user) => user == null || user.isAnonymous
      ? null
      : Account(name: PlayerProfile.shortName(user.displayName), photo: user.photoURL);

  /// Compte resté connecté depuis la dernière fois, ou null.
  Future<Account?> restoreAccount() async => _accountOf(await _auth.authStateChanges().first);

  /// Ouvre le choix du compte Google. Lève une [GameException] si la connexion échoue.
  Future<Account> signIn() async {
    try {
      await _google();
      final google = await GoogleSignIn.instance.authenticate();
      final credential = GoogleAuthProvider.credential(idToken: google.authentication.idToken);
      return _accountOf((await _auth.signInWithCredential(credential)).user)!;
    } on GoogleSignInException catch (e) {
      // Android répond aussi « annulé » quand la configuration Firebase est incomplète.
      throw GameException(e.code == GoogleSignInExceptionCode.canceled
          ? 'Connexion annulée. Si tu n’as rien annulé, la configuration Google de l’appli est incomplète.'
          : 'Connexion Google impossible (${e.code.name}).');
    }
  }

  Future<void> signOut() async {
    await _google();
    await GoogleSignIn.instance.signOut();
    await _auth.signOut();
  }

  /// Efface définitivement mon compte et mes données (côté serveur), puis me déconnecte.
  Future<void> deleteAccount() async {
    try {
      await _functions.httpsCallable('deleteAccount').call<Object?>();
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Suppression impossible, réessaie.'));
    }
    try {
      await _google();
      await GoogleSignIn.instance.disconnect(); // retire aussi l'accès accordé à l'appli
    } catch (_) {
      // Le compte est déjà supprimé : la déconnexion locale suffit.
    }
    await _auth.signOut();
  }

  Future<String> ensureSignedIn() async {
    final user = _auth.currentUser;
    if (user == null || user.isAnonymous) throw GameException('Connecte-toi avec Google.');
    return user.uid;
  }

  static String normalizeCode(String raw) => raw.trim().toUpperCase();

  static bool isValidCode(String code) => RegExp(r'^[A-Z]{4}$').hasMatch(code);

  String _randomCode() {
    final r = Random.secure();
    return String.fromCharCodes(
      List.generate(4, (_) => _alphabet.codeUnitAt(r.nextInt(_alphabet.length))),
    );
  }

  DocumentReference<Map<String, dynamic>> _game(String code) => _db.collection('games').doc(code);

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) => _db.collection('users').doc(uid);

  /// Enregistre mon profil pour les prochaines parties.
  Future<void> saveProfile(PlayerProfile profile) async {
    final uid = await ensureSignedIn();
    await _userDoc(uid).set(profile.toMap());
  }

  Future<String> createGame(PlayerProfile profile, [GameSettings settings = const GameSettings()]) async {
    final uid = await ensureSignedIn();
    await saveProfile(profile);
    for (var attempt = 0; attempt < 10; attempt++) {
      final code = _randomCode();
      final ref = _game(code);
      try {
        await _db.runTransaction((tx) async {
          if ((await tx.get(ref)).exists) throw GameException('code pris');
          tx.set(ref, {
            'hostUid': uid,
            'fugitiveUid': null,
            'status': 'lobby',
            ...settings.toMap(),
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.set(ref.collection('players').doc(uid), {
            ...profile.toMap(),
            'joinedAt': FieldValue.serverTimestamp(),
          });
        });
        return code;
      } on GameException {
        continue; // code déjà pris, on retente
      }
    }
    throw GameException('Impossible de créer la partie, réessaie.');
  }

  Future<void> joinGame(String rawCode, PlayerProfile profile) async {
    final uid = await ensureSignedIn();
    await saveProfile(profile);
    final code = normalizeCode(rawCode);
    final ref = _game(code);
    final snap = await ref.get();
    if (!snap.exists) throw GameException('Aucune partie avec ce code.');
    final game = Game.fromDoc(snap);
    final mine = ref.collection('players').doc(uid);
    if ((await mine.get()).exists) {
      await mine.update(profile.toMap());
      return;
    }
    if (game.status != 'lobby') throw GameException('Cette partie a déjà commencé.');
    await mine.set({...profile.toMap(), 'joinedAt': FieldValue.serverTimestamp()});
  }

  Stream<Game?> watchGame(String code) =>
      _game(code).snapshots().map((s) => s.exists ? Game.fromDoc(s) : null);

  Stream<List<Player>> watchPlayers(String code) => _game(code)
      .collection('players')
      .orderBy('joinedAt')
      .snapshots()
      .map((s) => s.docs.map((d) {
            final p = PlayerProfile.fromMap(d.data());
            return Player(
              uid: d.id,
              name: p.name,
              color: p.color,
              avatar: p.avatar,
              photo: p.photo,
              gpsReady: d.data()['gpsReady'] == true,
            );
          }).toList());

  Future<void> setFugitive(String code, String? uid) => _game(code).update({'fugitiveUid': uid});

  Future<void> setZone(String code, GameZone zone) => _game(code).update({'zone': zone.toMap()});

  /// Signale aux autres que la localisation de ce téléphone est active (ou ne l'est plus).
  Future<void> setGpsReady(String code, bool ready) async {
    final uid = await ensureSignedIn();
    await _game(code).collection('players').doc(uid).update({'gpsReady': ready});
  }

  /// Message lisible pour une erreur de Cloud Function. Un « NOT_FOUND » brut
  /// (sans message de notre part) veut dire que la fonction n'est pas déployée.
  static String _functionError(FirebaseFunctionsException e, String fallback) {
    if (e.code == 'not-found' && (e.message == null || e.message == 'NOT_FOUND')) {
      return 'Le serveur du jeu est introuvable : les Cloud Functions ne sont pas '
          'déployées (région europe-west1). Lance « firebase deploy --only functions,firestore:rules ».';
    }
    return e.message ?? fallback;
  }

  /// L'organisateur lance la partie (Cloud Function : vérifie fugitif et effectif).
  Future<void> startGame(String code) async {
    try {
      await _functions.httpsCallable('startGame').call({'code': code});
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Impossible de lancer la partie.'));
    }
  }

  Future<Reveal> getReveal(String code) async {
    try {
      final res = await _functions.httpsCallable('getReveal').call({'code': code});
      return Reveal.fromMap(res.data as Map<Object?, Object?>);
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Erreur de connexion.'));
    }
  }

  /// Un chasseur demande la capture : le serveur vérifie la distance (15 m) et laisse 10 s
  /// au fugitif pour répondre. Lève une [GameException] avec la raison du refus.
  Future<void> requestCapture(String code) async {
    try {
      final res = await _functions.httpsCallable('requestCapture').call({'code': code});
      final m = res.data as Map<Object?, Object?>;
      if (m['ok'] != true) throw GameException((m['message'] as String?) ?? 'Capture impossible.');
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Capture impossible.'));
    }
  }

  /// Le fugitif confirme (`accept`) ou conteste une demande de capture.
  Future<void> answerCapture(String code, {required bool accept}) async {
    try {
      await _functions.httpsCallable('answerCapture').call({'code': code, 'accept': accept});
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Réponse impossible.'));
    }
  }

  /// Achat d'un indice. Renvoie les points restants et les indices ; lève une [GameException]
  /// avec la raison du refus.
  Future<ClueShop> buyClue(String code, ClueType type) async {
    try {
      final res = await _functions.httpsCallable('buyClue').call({'code': code, 'type': type.name});
      return ClueShop.fromMap(res.data as Map<Object?, Object?>);
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Achat impossible.'));
    }
  }

  /// Le fugitif pose un leurre ou brouille la prochaine apparition.
  Future<FugitivePowers> usePower(String code, Power power) async {
    try {
      final res = await _functions.httpsCallable('usePower').call({'code': code, 'power': power.name});
      return FugitivePowers.fromMap(res.data as Map<Object?, Object?>);
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Capacité indisponible.'));
    }
  }

  /// Le fugitif abandonne : le serveur met fin à la partie.
  Future<void> abandon(String code) async {
    try {
      await _functions.httpsCallable('abandon').call({'code': code});
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Abandon impossible.'));
    }
  }

  /// Enregistre le jeton de notification de ce téléphone, pour recevoir les alertes.
  Future<void> registerForAlerts(String code) async {
    final uid = await ensureSignedIn();
    // Déprécié au profit de l'inscription par identifiant d'installation, qui demanderait
    // aussi de changer l'envoi côté serveur : le jeton reste pris en charge.
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) await _game(code).collection('tokens').doc(uid).set({'token': token});
  }

  /// Bouton d'alerte : arrête la partie et partage ma position avec les autres joueurs.
  Future<void> distress(String code) async {
    try {
      await _functions.httpsCallable('distress').call({'code': code});
    } on FirebaseFunctionsException catch (e) {
      throw GameException(_functionError(e, 'Alerte non envoyée.'));
    }
  }

  /// Les alertes de la partie, les plus anciennes d'abord.
  Stream<List<DistressAlert>> watchAlerts(String code) => _game(code).collection('alerts').snapshots().map(
      (s) => s.docs.map((d) => DistressAlert.fromMap(d.id, d.data())).toList()..sort((a, b) => a.at.compareTo(b.at)));

  /// Envoie ma position. Personne ne peut la relire côté client (voir firestore.rules).
  Future<void> sendPosition(String code, double lat, double lng, double accuracy, {int? battery}) async {
    final uid = await ensureSignedIn();
    await _game(code).collection('positions').doc(uid).set({
      'lat': lat,
      'lng': lng,
      'accuracy': accuracy,
      'battery': ?battery,
      'at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> leave(String code) async {
    final uid = await ensureSignedIn();
    await _game(code).collection('players').doc(uid).delete();
  }
}
