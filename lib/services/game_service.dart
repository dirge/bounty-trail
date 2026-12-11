import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Une partie en salle d'attente.
class Game {
  Game({required this.code, required this.hostUid, this.fugitiveUid, required this.status});

  final String code;
  final String hostUid;
  final String? fugitiveUid;
  final String status;

  factory Game.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data()!;
    return Game(
      code: doc.id,
      hostUid: d['hostUid'] as String,
      fugitiveUid: d['fugitiveUid'] as String?,
      status: d['status'] as String,
    );
  }
}

class Player {
  Player({required this.uid, required this.name});

  final String uid;
  final String name;
}

class GameException implements Exception {
  GameException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Accès à Firebase : connexion anonyme, création/jonction de partie, lobby.
/// Les instances Firebase ne sont lues qu'à l'usage, pour faciliter les tests.
class GameService {
  static const maxPlayers = 4;
  // Sans I, O, 0, 1 pour éviter les confusions à l'oral.
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ';

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  String? get currentUid => _auth.currentUser?.uid;

  Future<String> ensureSignedIn() async {
    final user = _auth.currentUser ?? (await _auth.signInAnonymously()).user;
    return user!.uid;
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

  Future<String> createGame(String name) async {
    final uid = await ensureSignedIn();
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
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.set(ref.collection('players').doc(uid), {
            'name': name,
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

  Future<void> joinGame(String rawCode, String name) async {
    final uid = await ensureSignedIn();
    final code = normalizeCode(rawCode);
    final ref = _game(code);
    final snap = await ref.get();
    if (!snap.exists) throw GameException('Aucune partie avec ce code.');
    final game = Game.fromDoc(snap);
    final mine = ref.collection('players').doc(uid);
    if ((await mine.get()).exists) {
      await mine.update({'name': name});
      return;
    }
    if (game.status != 'lobby') throw GameException('Cette partie a déjà commencé.');
    await mine.set({'name': name, 'joinedAt': FieldValue.serverTimestamp()});
  }

  Stream<Game?> watchGame(String code) =>
      _game(code).snapshots().map((s) => s.exists ? Game.fromDoc(s) : null);

  Stream<List<Player>> watchPlayers(String code) => _game(code)
      .collection('players')
      .orderBy('joinedAt')
      .snapshots()
      .map((s) => s.docs.map((d) => Player(uid: d.id, name: d.data()['name'] as String)).toList());

  Future<void> setFugitive(String code, String? uid) => _game(code).update({'fugitiveUid': uid});

  Future<void> leave(String code) async {
    final uid = await ensureSignedIn();
    await _game(code).collection('players').doc(uid).delete();
  }
}
