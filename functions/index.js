'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const schedule = require('./schedule');
const { notReady } = require('./players');
const { outcomeFor } = require('./outcome');

initializeApp();
const db = getFirestore();
const opts = { region: 'europe-west1' };
const POSITION_MAX_AGE_MS = 3 * 60 * 1000;

function gameRef(code) {
  if (typeof code !== 'string' || !/^[A-Z]{4}$/.test(code)) {
    throw new HttpsError('invalid-argument', 'Code de partie invalide.');
  }
  return db.collection('games').doc(code);
}

function requireAuth(request) {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Connexion requise.');
  return request.auth.uid;
}

// Termine la partie, une seule fois : la première cause enregistrée fait foi, même si
// deux événements arrivent en même temps (ex. capture et temps écoulé). Renvoie l'issue.
async function endGame(ref, cause, { capturerUid, endedAtMs } = {}) {
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (game.status === 'over') return game.result;
    if (game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    const result = { ...outcomeFor(cause, { capturerUid }), endedAt: Timestamp.fromMillis(endedAtMs || Date.now()) };
    tx.update(ref, { status: 'over', result });
    return result;
  });
}

// Issue telle que l'appli la reçoit (dates en ms).
function publicResult(r) {
  return {
    cause: r.cause,
    winner: r.winner,
    prize: r.prize,
    capturerUid: r.capturerUid || null,
    endedAt: r.endedAt.toMillis(),
  };
}

// L'organisateur lance la partie : le fugitif doit être choisi, 2 joueurs minimum,
// et chaque téléphone doit avoir confirmé que sa localisation est active.
exports.startGame = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Partie introuvable.');
    const game = snap.data();
    if (game.hostUid !== uid) throw new HttpsError('permission-denied', "Seul l'organisateur lance la partie.");
    if (game.status !== 'lobby') throw new HttpsError('failed-precondition', 'Partie déjà lancée.');
    const cfgErr = schedule.validateConfig({
      huntMin: game.huntMin === undefined ? schedule.DEFAULTS.huntMin : game.huntMin,
      revealEveryMin: game.revealEveryMin === undefined ? schedule.DEFAULTS.revealEveryMin : game.revealEveryMin,
    });
    if (cfgErr) throw new HttpsError('failed-precondition', cfgErr);
    if (!game.fugitiveUid) throw new HttpsError('failed-precondition', 'Choisis un fugitif.');
    const players = await tx.get(ref.collection('players'));
    if (players.size < 2) throw new HttpsError('failed-precondition', 'Il faut au moins 2 joueurs.');
    if (!players.docs.some((d) => d.id === game.fugitiveUid)) {
      throw new HttpsError('failed-precondition', 'Le fugitif a quitté la partie.');
    }
    const waiting = notReady(players.docs.map((d) => d.data()));
    if (waiting.length) {
      throw new HttpsError('failed-precondition', `GPS pas prêt : ${waiting.join(', ')}. La localisation doit être activée (et l'appli à jour).`);
    }
    tx.update(ref, { status: 'running', startedAt: Timestamp.now() });
  });
  return { ok: true };
});

// Seule porte d'accès au cercle du fugitif. Un chasseur n'obtient le cercle que
// pendant une fenêtre d'apparition ; le même cercle est servi à tous les chasseurs.
// Le fugitif reçoit le calendrier (pour être prévenu), jamais le cercle.
exports.getReveal = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const [gameSnap, meSnap] = await Promise.all([ref.get(), ref.collection('players').doc(uid).get()]);
  if (!gameSnap.exists || !meSnap.exists) throw new HttpsError('permission-denied', 'Tu ne fais pas partie de cette partie.');
  const game = gameSnap.data();
  if (game.status !== 'running' && game.status !== 'over') {
    throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
  }

  const now = Date.now();
  const cfg = schedule.configOf(game);
  const st = schedule.state(game.startedAt.toMillis(), now, cfg);
  // `config` : ce que le serveur applique réellement (affiché dans l'app pour diagnostiquer).
  const base = {
    phase: st.phase,
    now,
    nextRevealAt: st.nextRevealAt || null,
    huntEndsAt: st.huntEndsAt,
    config: { huntMin: cfg.huntMs / 60000, revealEveryMin: cfg.revealEveryMs / 60000 },
  };
  // Fin de partie : déjà enregistrée, ou le temps vient de s'écouler (le premier appel
  // qui le constate l'enregistre). Plus aucun cercle n'est servi.
  if (game.status === 'over' || st.phase === 'over') {
    const result = game.status === 'over' ? game.result : await endGame(ref, 'time', { endedAtMs: st.huntEndsAt });
    return { ...base, phase: 'over', nextRevealAt: null, circle: null, result: publicResult(result) };
  }
  const isFugitive = uid === game.fugitiveUid;
  if (!st.current) return { ...base, circle: null };
  base.revealStartsAt = st.current.startsAt;
  base.revealEndsAt = st.current.endsAt;
  if (isFugitive) return { ...base, circle: null };

  const revealRef = ref.collection('reveals').doc(String(st.current.index));
  const circle = await db.runTransaction(async (tx) => {
    const existing = await tx.get(revealRef);
    if (existing.exists) return existing.data();
    const posSnap = await tx.get(ref.collection('positions').doc(game.fugitiveUid));
    if (!posSnap.exists) return { reason: 'no-position' };
    const pos = posSnap.data();
    if (now - pos.at.toMillis() > POSITION_MAX_AGE_MS) return { reason: 'stale-position' };
    const c = schedule.makeCircle(pos.lat, pos.lng, st.current.diameterM);
    tx.set(revealRef, c);
    return c;
  });
  if (circle.reason) return { ...base, circle: null, reason: circle.reason };
  return { ...base, circle: { lat: circle.lat, lng: circle.lng, radiusM: circle.radiusM } };
});
