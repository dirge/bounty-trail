'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const distress = require('./distress');
const schedule = require('./schedule');
const { notReady } = require('./players');
const { outcomeFor } = require('./outcome');
const capture = require('./capture');
const { atAbandon } = require('./abandon');
const signal = require('./signal');
const { validateZone } = require('./zone');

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
// `prizePct` : ce qui reste de la prime après les pénalités.
function finish(tx, ref, cause, { capturerUid, endedAtMs, prizePct }) {
  const result = { ...outcomeFor(cause, { capturerUid }), prizePct, endedAt: Timestamp.fromMillis(endedAtMs) };
  tx.update(ref, { status: 'over', result });
  return result;
}

function huntEndsAtOf(game) {
  return game.startedAt.toMillis() + schedule.configOf(game).huntMs;
}

// Dernière position du fugitif (null s'il n'en a envoyé aucune) et état de son signal à nowMs.
// `get` : lecture directe, ou celle d'une transaction (à faire avant toute écriture).
async function readSignal(get, ref, game, nowMs) {
  const snap = await get(ref.collection('positions').doc(game.fugitiveUid));
  const pos = snap.exists ? snap.data() : null;
  const lastAtMs = pos ? pos.at.toMillis() : game.startedAt.toMillis();
  const st = signal.status({ gaps: game.signal && game.signal.gaps, lastAtMs, nowMs, huntEndsAtMs: huntEndsAtOf(game) });
  return { ...st, pos, lastAtMs };
}

// Capture validée à l'instant endedAtMs : la prime tient compte des coupures jusque-là.
async function finishCapture(tx, ref, game, endedAtMs) {
  const sig = await readSignal((r) => tx.get(r), ref, game, endedAtMs);
  return finish(tx, ref, 'capture', { capturerUid: game.capture.hunterUid, endedAtMs, prizePct: sig.prizePct });
}

// Ce qui est échu avant l'appel en cours, et que personne n'a encore constaté :
// - demande de capture restée sans réponse au bout de 10 s : le fugitif ne peut pas refuser
//   de se laisser capturer, la capture est validée (règles v0.6 §8) ;
// - signal perdu 5 minutes cumulées : le fugitif est disqualifié (§9).
// Renvoie l'issue si la partie est (ou vient d'être) terminée ainsi, sinon null.
async function settleDue(ref, nowMs) {
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game || game.status !== 'running') return null;
    const c = game.capture;
    if (c && c.state === 'pending' && c.expiresAt.toMillis() <= nowMs) {
      return finishCapture(tx, ref, game, c.expiresAt.toMillis());
    }
    const sig = await readSignal((r) => tx.get(r), ref, game, nowMs);
    if (sig.disqualifiedAtMs === null) return null;
    return finish(tx, ref, signal.causeFor(sig.pos && sig.pos.battery), { endedAtMs: sig.disqualifiedAtMs, prizePct: sig.prizePct });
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
    if (next === 'capture') return finishCapture(tx, ref, game, c.expiresAt.toMillis());
    const sig = await readSignal((r) => tx.get(r), ref, game, huntEndsAtMs);
    return finish(tx, ref, 'time', { endedAtMs: huntEndsAtMs, prizePct: sig.prizePct });
  });
}

// Issue telle que l'appli la reçoit (dates en ms).
function publicResult(r) {
  return {
    cause: r.cause,
    winner: r.winner,
    prize: r.prize,
    prizePct: r.prizePct === undefined ? 100 : r.prizePct,
    capturerUid: r.capturerUid || null,
    endedAt: r.endedAt.toMillis(),
  };
}

// L'organisateur lance la partie : zone définie, fugitif choisi, 2 joueurs minimum,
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
    const zoneErr = validateZone(game.zone);
    if (zoneErr) throw new HttpsError('failed-precondition', zoneErr);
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

// Cercle calculé une seule fois puis figé sous `id` : tous les chasseurs reçoivent le même.
// `source` donne la position de départ, ou une raison de ne pas fabriquer de cercle.
async function frozenCircle(ref, id, source) {
  const revealRef = ref.collection('reveals').doc(id);
  return db.runTransaction(async (tx) => {
    const existing = await tx.get(revealRef);
    if (existing.exists) return existing.data();
    const { reason, pos, diameterM } = await source(tx);
    if (reason) return { reason };
    const c = schedule.makeCircle(pos.lat, pos.lng, diameterM);
    tx.set(revealRef, c);
    return c;
  });
}

const publicCircle = (c) => ({ lat: c.lat, lng: c.lng, radiusM: c.radiusM });

// Seule porte d'accès au cercle du fugitif. Un chasseur n'obtient le cercle que
// pendant une fenêtre d'apparition, ou figé sur la dernière position connue quand le
// signal est perdu depuis 2 minutes ; le même cercle est servi à tous les chasseurs.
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
  const settled = await settleDue(ref, now);
  if (settled) game = { ...game, status: 'over', result: settled };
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
  const sig = await readSignal((r) => r.get(), ref, game, now);
  base.prizePct = sig.prizePct;
  base.signalLostMs = sig.totalMs;

  // Signal perdu : ni apparition ni indice. Au-delà de la tolérance, les chasseurs voient
  // en continu la dernière position connue, figée.
  if (sig.currentMs) {
    base.signalLostSince = sig.lastAtMs;
    if (isFugitive || sig.currentMs < signal.TOLERANCE_MS || !sig.pos) return { ...base, circle: null };
    const diameterM = schedule.diameterAt(sig.lastAtMs - game.startedAt.toMillis(), cfg);
    const c = await frozenCircle(ref, `lost-${sig.lastAtMs}`, async () => ({ pos: sig.pos, diameterM }));
    return { ...base, circle: null, lastKnown: { ...publicCircle(c), at: sig.lastAtMs } };
  }

  if (!st.current) return { ...base, circle: null };
  base.revealStartsAt = st.current.startsAt;
  base.revealEndsAt = st.current.endsAt;
  if (isFugitive) return { ...base, circle: null };

  const circle = await frozenCircle(ref, String(st.current.index), async (tx) => {
    const posSnap = await tx.get(ref.collection('positions').doc(game.fugitiveUid));
    if (!posSnap.exists) return { reason: 'no-position' };
    const pos = posSnap.data();
    if (now - pos.at.toMillis() > POSITION_MAX_AGE_MS) return { reason: 'stale-position' };
    return { pos, diameterM: st.current.diameterM };
  });
  if (circle.reason) return { ...base, circle: null, reason: circle.reason };
  return { ...base, circle: publicCircle(circle) };
});

// Compte les coupures du fugitif : sans ce déclencheur, une coupure serait oubliée dès la
// reconnexion si personne n'avait interrogé le serveur entre-temps.
exports.trackSignal = onDocumentWritten({ ...opts, document: 'games/{code}/positions/{uid}' }, async (event) => {
  const { before, after } = event.data;
  if (!after.exists) return;
  const ref = db.collection('games').doc(event.params.code);
  await db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game || game.status !== 'running' || event.params.uid !== game.fugitiveUid) return;
    const previous = before.exists ? before.data() : null;
    const fromMs = previous ? previous.at.toMillis() : game.startedAt.toMillis();
    const sig = signal.status({
      gaps: game.signal && game.signal.gaps,
      lastAtMs: fromMs,
      nowMs: after.data().at.toMillis(),
      huntEndsAtMs: huntEndsAtOf(game),
    });
    if (!sig.currentMs) return;
    tx.update(ref, { [`signal.gaps.${fromMs}`]: sig.currentMs });
    // Reconnexion après 5 minutes cumulées : trop tard. Une capture restée sans réponse avant
    // la coupure est laissée à settleDue.
    const c = game.capture;
    if (sig.disqualifiedAtMs === null || (c && c.state === 'pending')) return;
    finish(tx, ref, signal.causeFor(previous && previous.battery), { endedAtMs: sig.disqualifiedAtMs, prizePct: sig.prizePct });
  });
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
  await settleDue(ref, nowMs); // demande ancienne sans réponse, ou disqualification : tranchées d'abord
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
    if (accept || expired) return finishCapture(tx, ref, game, accept ? nowMs : c.expiresAt.toMillis());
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
  await settleDue(ref, nowMs); // abandonner après coup n'efface pas une disqualification
  const result = await db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game) throw new HttpsError('not-found', 'Partie introuvable.');
    if (uid !== game.fugitiveUid) throw new HttpsError('permission-denied', 'Seul le fugitif peut abandonner la partie.');
    if (game.status === 'over') return game.result;
    if (game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    const st = schedule.state(game.startedAt.toMillis(), nowMs, schedule.configOf(game));
    const c = game.capture;
    const cause = atAbandon(c, st.phase === 'over');
    if (cause === 'capture') return finishCapture(tx, ref, game, Math.min(nowMs, c.expiresAt.toMillis()));
    const endedAtMs = cause === 'time' ? st.huntEndsAt : nowMs;
    const sig = await readSignal((r) => tx.get(r), ref, game, endedAtMs);
    return finish(tx, ref, cause, { endedAtMs, prizePct: sig.prizePct });
  });
  return { result: publicResult(result) };
});

// Bouton d'alerte (règles v0.6 §11) : la partie s'arrête pour tous et la position du joueur en
// difficulté est partagée avec les autres. Aucun préalable (ni capture ni signal à trancher) :
// la sécurité passe avant le jeu. Seul cas où une position exacte sort du serveur ; elle est
// écrite dans games/{code}/alerts/{uid}, lisible par les seuls joueurs de la partie.
exports.distress = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const nowMs = Date.now();
  const name = await db.runTransaction(async (tx) => {
    const alertRef = ref.collection('alerts').doc(uid);
    const [gameSnap, meSnap, posSnap, alertSnap] = await Promise.all([
      tx.get(ref),
      tx.get(ref.collection('players').doc(uid)),
      tx.get(ref.collection('positions').doc(uid)),
      tx.get(alertRef),
    ]);
    if (!gameSnap.exists || !meSnap.exists) throw new HttpsError('permission-denied', 'Tu ne fais pas partie de cette partie.');
    const game = gameSnap.data();
    if (!distress.canRaise(game)) throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    if (alertSnap.exists) return null; // nouvel essai d'une alerte déjà enregistrée
    tx.set(alertRef, distress.alertFor(meSnap.data().name, positionOf(posSnap), nowMs));
    if (game.status === 'running') finish(tx, ref, 'distress', { endedAtMs: nowMs, prizePct: 100 });
    return meSnap.data().name || '?';
  });
  // L'alerte est enregistrée : une notification ratée ne doit pas la faire échouer.
  if (name !== null) {
    try {
      await notifyDistress(ref, uid, name);
    } catch (e) {
      console.error('Notification d’alerte non envoyée', e);
    }
  }
  return { ok: true };
});

async function notifyDistress(ref, senderUid, name) {
  const [players, tokens] = await Promise.all([ref.collection('players').get(), ref.collection('tokens').get()]);
  const list = distress.recipients(
    Object.fromEntries(tokens.docs.map((d) => [d.id, d.data().token])),
    players.docs.map((d) => d.id),
    senderUid,
  );
  if (!list.length) return;
  const res = await getMessaging().sendEachForMulticast(distress.messageFor(name, ref.id, list));
  if (res.failureCount) console.error('Notifications d’alerte en échec', res.responses.filter((r) => !r.success).map((r) => r.error.code));
}
