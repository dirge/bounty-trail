'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const schedule = require('./schedule');
const { notReady } = require('./players');
const { outcomeFor } = require('./outcome');
const capture = require('./capture');
const { atAbandon } = require('./abandon');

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

// Enregistre la fin de partie dans la transaction en cours. Renvoie l'issue. L'appelant a
// vérifié dans la même transaction que la partie est en cours : la première cause fait foi.
function finish(tx, ref, cause, { capturerUid, endedAtMs } = {}) {
  const result = { ...outcomeFor(cause, { capturerUid }), endedAt: Timestamp.fromMillis(endedAtMs || Date.now()) };
  tx.update(ref, { status: 'over', result });
  return result;
}

// Demande de capture restée sans réponse au bout de 10 s : le fugitif ne peut pas refuser
// de se laisser capturer, la capture est validée (règles v0.6 §8). Renvoie l'issue si la
// partie est (ou vient d'être) terminée par une capture, sinon null.
async function settleExpiredCapture(ref, nowMs) {
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    const c = game.capture;
    if (game.status !== 'running' || !c || c.state !== 'pending' || c.expiresAt.toMillis() > nowMs) return null;
    return finish(tx, ref, 'capture', { capturerUid: c.hunterUid, endedAtMs: c.expiresAt.toMillis() });
  });
}

// Temps écoulé : enregistre la fin de partie, sauf si une demande de capture attend encore
// sa réponse (renvoie alors null). La décision se prend sur la partie relue dans la transaction.
async function settleTimeUp(ref, nowMs, huntEndsAtMs) {
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (game.status === 'over') return game.result;
    const c = game.capture;
    const next = capture.atTimeUp(c && { state: c.state, expiresAtMs: c.expiresAt.toMillis() }, nowMs);
    if (next === 'wait') return null;
    if (next === 'capture') return finish(tx, ref, 'capture', { capturerUid: c.hunterUid, endedAtMs: c.expiresAt.toMillis() });
    return finish(tx, ref, 'time', { endedAtMs: huntEndsAtMs });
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
  let game = gameSnap.data();
  if (game.status !== 'running' && game.status !== 'over') {
    throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
  }

  const now = Date.now();
  const captured = await settleExpiredCapture(ref, now);
  if (captured) game = { ...game, status: 'over', result: captured };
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
    const result = game.status === 'over' ? game.result : await settleTimeUp(ref, now, st.huntEndsAt);
    // Capture demandée juste avant la fin : la partie reste ouverte le temps de la réponse.
    if (!result) return { ...base, phase: 'hunt', circle: null };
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

function positionOf(snap) {
  if (!snap.exists) return null;
  const d = snap.data();
  return { lat: d.lat, lng: d.lng, atMs: d.at.toMillis() };
}

// Un chasseur demande la capture. Le serveur vérifie la distance (15 m) d'après les deux
// dernières positions, puis ouvre une fenêtre de 10 s pour que le fugitif réponde ; la
// demande est écrite dans la partie (lisible par les joueurs, sans aucune position).
exports.requestCapture = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const nowMs = Date.now();
  await settleExpiredCapture(ref, nowMs); // une demande ancienne sans réponse est tranchée d'abord
  const answer = await db.runTransaction(async (tx) => {
    const [gameSnap, meSnap] = await Promise.all([tx.get(ref), tx.get(ref.collection('players').doc(uid))]);
    if (!gameSnap.exists || !meSnap.exists) throw new HttpsError('permission-denied', 'Tu ne fais pas partie de cette partie.');
    const game = gameSnap.data();
    if (game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    if (uid === game.fugitiveUid) throw new HttpsError('permission-denied', 'Le fugitif ne peut pas se capturer.');
    const st = schedule.state(game.startedAt.toMillis(), nowMs, schedule.configOf(game));
    if (st.phase === 'over') throw new HttpsError('failed-precondition', 'La chasse est terminée.');

    const [hunter, fugitive] = await Promise.all([
      tx.get(ref.collection('positions').doc(uid)),
      tx.get(ref.collection('positions').doc(game.fugitiveUid)),
    ]);
    const lockKey = `captureLock.${uid}`;
    const check = capture.checkRequest({
      hunterPos: positionOf(hunter),
      fugitivePos: positionOf(fugitive),
      nowMs,
      pending: !!game.capture && game.capture.state === 'pending',
      lockUntilMs: (game.captureLock && game.captureLock[uid]) || 0,
    });
    if (!check.ok) {
      if (check.lock) tx.update(ref, { [lockKey]: nowMs + capture.RETRY_DELAY_MS });
      return { ok: false, reason: check.reason, message: check.message };
    }
    const expiresAtMs = nowMs + capture.CONFIRM_WINDOW_MS;
    tx.update(ref, {
      capture: {
        state: 'pending',
        hunterUid: uid,
        hunterName: meSnap.data().name || '?',
        requestedAt: Timestamp.fromMillis(nowMs),
        expiresAt: Timestamp.fromMillis(expiresAtMs),
      },
      [lockKey]: nowMs + capture.RETRY_DELAY_MS,
    });
    return { ok: true, expiresAt: expiresAtMs };
  });
  return answer;
});

// Le fugitif répond à une demande de capture : il la confirme, ou la conteste (GPS imprécis).
// Contestée, la demande tombe et le chasseur patiente avant de retenter. Une demande
// restée sans réponse plus de 10 s est validée d'office.
exports.answerCapture = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const accept = request.data.accept === true;
  const nowMs = Date.now();
  const result = await db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game) throw new HttpsError('not-found', 'Partie introuvable.');
    if (uid !== game.fugitiveUid) throw new HttpsError('permission-denied', 'Seul le fugitif répond à une capture.');
    if (game.status === 'over') return game.result;
    const c = game.capture;
    if (game.status !== 'running' || !c || c.state !== 'pending') {
      throw new HttpsError('failed-precondition', 'Aucune demande de capture en cours.');
    }
    const expired = c.expiresAt.toMillis() <= nowMs;
    if (accept || expired) return finish(tx, ref, 'capture', { capturerUid: c.hunterUid, endedAtMs: accept ? nowMs : c.expiresAt.toMillis() });
    tx.update(ref, { 'capture.state': 'declined' });
    return null;
  });
  return result ? { result: publicResult(result) } : { declined: true };
});

// Le fugitif abandonne (la double confirmation est faite par l'appli) : la partie se termine.
// Un chasseur, lui, quitte simplement la partie en supprimant sa fiche.
exports.abandon = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const nowMs = Date.now();
  const result = await db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game) throw new HttpsError('not-found', 'Partie introuvable.');
    if (uid !== game.fugitiveUid) throw new HttpsError('permission-denied', 'Seul le fugitif peut abandonner la partie.');
    if (game.status === 'over') return game.result;
    if (game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    const st = schedule.state(game.startedAt.toMillis(), nowMs, schedule.configOf(game));
    const c = game.capture;
    const cause = atAbandon(c, st.phase === 'over');
    if (cause === 'capture') {
      return finish(tx, ref, cause, { capturerUid: c.hunterUid, endedAtMs: Math.min(nowMs, c.expiresAt.toMillis()) });
    }
    return finish(tx, ref, cause, { endedAtMs: cause === 'time' ? st.huntEndsAt : nowMs });
  });
  return { result: publicResult(result) };
});
