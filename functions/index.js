'use strict';

const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentWritten } = require('firebase-functions/v2/firestore');
const functionsV1 = require('firebase-functions/v1'); // suppression d'un compte : pas de déclencheur v2
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, Timestamp, FieldValue } = require('firebase-admin/firestore');
const { getAuth } = require('firebase-admin/auth');
const account = require('./account');
const retention = require('./retention');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { getMessaging } = require('firebase-admin/messaging');
const distress = require('./distress');
const schedule = require('./schedule');
const { notReady } = require('./players');
const { outcomeFor } = require('./outcome');
const capture = require('./capture');
const { atAbandon } = require('./abandon');
const signal = require('./signal');
const zone = require('./zone');
const { prizePct } = require('./prize');
const clues = require('./clues');
const powers = require('./powers');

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
  if (!request.auth || !request.auth.token.firebase || request.auth.token.firebase.sign_in_provider !== 'google.com') {
    throw new HttpsError('unauthenticated', 'Connexion avec Google requise.');
  }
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

// Sorties de zone du fugitif, hors de portée des joueurs (voir firestore.rules).
const zoneRefOf = (ref) => ref.collection('server').doc('zone');
// Points et indices : historique du fugitif, nombre d'achats, porte-monnaie de chaque chasseur.
// Aucune règle ne les ouvre aux clients (voir firestore.rules).
const trailRefOf = (ref) => ref.collection('server').doc('trail');
const countRefOf = (ref) => ref.collection('server').doc('clues');
const powersRefOf = (ref) => ref.collection('server').doc('powers'); // leurres et brouillages
const walletRefOf = (ref, uid) => ref.collection('wallets').doc(uid);

// Signal et sorties de zone à nowMs, à partir de la dernière position (null s'il n'en a envoyé
// aucune) et du suivi des sorties.
// -> { pos, lastAtMs, signal, zone, zoneState, prizePct, disqualified: { atMs, cause } | null }
function assess(game, pos, zoneState, nowMs) {
  const huntEndsAtMs = huntEndsAtOf(game);
  const lastAtMs = pos ? pos.at.toMillis() : game.startedAt.toMillis();
  const sig = signal.status({ gaps: game.signal && game.signal.gaps, lastAtMs, nowMs, huntEndsAtMs });
  const out = zone.status(zoneState, { nowMs, huntEndsAtMs });
  const due = [
    { atMs: sig.disqualifiedAtMs, cause: signal.causeFor(pos && pos.battery) },
    { atMs: out.disqualifiedAtMs, cause: 'out-of-zone' },
  ].filter((d) => d.atMs !== null).sort((a, b) => a.atMs - b.atMs)[0] || null;
  const pct = prizePct([...sig.penalized, ...out.penalized], due ? due.atMs : Infinity);
  return { pos, lastAtMs, signal: sig, zone: out, zoneState, prizePct: pct, disqualified: due };
}

// `get` : lecture directe, ou celle d'une transaction (à faire avant toute écriture).
async function readFugitive(get, ref, game, nowMs) {
  const [posSnap, zoneSnap] = await Promise.all([
    get(ref.collection('positions').doc(game.fugitiveUid)),
    get(zoneRefOf(ref)),
  ]);
  return assess(game, posSnap.exists ? posSnap.data() : null, zoneSnap.exists ? zoneSnap.data() : {}, nowMs);
}

// Capture validée à l'instant endedAtMs : la prime tient compte des pénalités jusque-là.
async function finishCapture(tx, ref, game, endedAtMs) {
  const f = await readFugitive((r) => tx.get(r), ref, game, endedAtMs);
  return finish(tx, ref, 'capture', { capturerUid: game.capture.hunterUid, endedAtMs, prizePct: f.prizePct });
}

// Ce qui est échu avant l'appel en cours, et que personne n'a encore constaté :
// - demande de capture restée sans réponse au bout de 10 s : le fugitif ne peut pas refuser
//   de se laisser capturer, la capture est validée (règles v0.6 §8) ;
// - signal perdu, ou fugitif hors zone, 5 minutes cumulées : il est disqualifié (§9).
// Renvoie l'issue si la partie est (ou vient d'être) terminée ainsi, sinon null.
async function settleDue(ref, nowMs) {
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game || game.status !== 'running') return null;
    const c = game.capture;
    if (c && c.state === 'pending' && c.expiresAt.toMillis() <= nowMs) {
      return finishCapture(tx, ref, game, c.expiresAt.toMillis());
    }
    const f = await readFugitive((r) => tx.get(r), ref, game, nowMs);
    if (!f.disqualified) return null;
    return finish(tx, ref, f.disqualified.cause, { endedAtMs: f.disqualified.atMs, prizePct: f.prizePct });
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
    const f = await readFugitive((r) => tx.get(r), ref, game, huntEndsAtMs);
    return finish(tx, ref, 'time', { endedAtMs: huntEndsAtMs, prizePct: f.prizePct });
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
    const zoneErr = zone.validateZone(game.zone);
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

// Cercle affiché en continu pendant une sortie de zone. Figé tant que le fugitif est dedans :
// des cercles renouvelés à chaque appel permettraient, superposés, de retrouver sa position.
async function zoneCircle(ref, since, pos, diameterM) {
  const revealRef = ref.collection('reveals').doc(`zone-${since}`);
  return db.runTransaction(async (tx) => {
    const existing = await tx.get(revealRef);
    if (existing.exists && zone.distanceM(pos, existing.data()) <= existing.data().radiusM) return existing.data();
    const c = schedule.makeCircle(pos.lat, pos.lng, diameterM);
    tx.set(revealRef, c);
    return c;
  });
}

const publicCircle = (c) => ({ lat: c.lat, lng: c.lng, radiusM: c.radiusM });

// Points, prix et indices déjà achetés d'un chasseur, tels que l'appli les reçoit.
function shopOf(wallet, elapsedMs, nowMs, cfg) {
  const bought = Object.values((wallet && wallet.clues) || {}).filter((c) => !c.expiresAt || c.expiresAt > nowMs);
  return {
    points: clues.pointsOf(elapsedMs, wallet && wallet.spent),
    offers: clues.offers(wallet, elapsedMs, cfg),
    clues: bought.sort((a, b) => a.at - b.at),
  };
}

// Achat d'un indice (règles v0.7 §6). L'indice est calculé ici : le téléphone du chasseur ne
// reçoit jamais la position du fugitif. Rien n'est débité s'il n'y a rien à montrer.
exports.buyClue = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const type = request.data.type;
  const nowMs = Date.now();
  await settleDue(ref, nowMs);
  return db.runTransaction(async (tx) => {
    const [gameSnap, meSnap] = await Promise.all([tx.get(ref), tx.get(ref.collection('players').doc(uid))]);
    if (!gameSnap.exists || !meSnap.exists) throw new HttpsError('permission-denied', 'Tu ne fais pas partie de cette partie.');
    const game = gameSnap.data();
    if (game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    if (uid === game.fugitiveUid) throw new HttpsError('permission-denied', 'Seuls les chasseurs achètent des indices.');
    const cfg = schedule.configOf(game);
    if (schedule.state(game.startedAt.toMillis(), nowMs, cfg).phase === 'over') {
      throw new HttpsError('failed-precondition', 'La chasse est terminée.');
    }
    const elapsedMs = nowMs - game.startedAt.toMillis();
    const [walletSnap, posSnap, trailSnap, countSnap, powersSnap] = await Promise.all([
      tx.get(walletRefOf(ref, uid)),
      tx.get(ref.collection('positions').doc(game.fugitiveUid)),
      tx.get(trailRefOf(ref)),
      tx.get(countRefOf(ref)),
      tx.get(powersRefOf(ref)),
    ]);
    const wallet = walletSnap.exists ? walletSnap.data() : {};
    const refused = clues.refusal(type, { wallet, elapsedMs, nowMs, cfg });
    if (refused) throw new HttpsError('failed-precondition', refused);
    const pos = posSnap.exists ? posSnap.data() : null;
    if (!pos || nowMs - pos.at.toMillis() > signal.LOST_AFTER_MS) {
      throw new HttpsError('failed-precondition', 'Signal du fugitif perdu : aucun indice pour le moment.');
    }

    const clue = { type, at: nowMs };
    // Leurre posé : cet achat, et lui seul, est faussé. Le chasseur n'en sait rien.
    const decoyed = !!(powersSnap.exists && powersSnap.data().armed);
    // Cercle figé tant que le fugitif est dedans : des cercles renouvelés à chaque achat
    // permettraient, superposés, de retrouver sa position.
    let fresh = null;
    const frozen = async (id, diameterM) => {
      const circleRef = ref.collection('reveals').doc(id);
      const existing = await tx.get(circleRef);
      if (existing.exists && zone.distanceM(pos, existing.data()) <= existing.data().radiusM) return existing.data();
      const circle = schedule.makeCircle(pos.lat, pos.lng, diameterM);
      fresh = [circleRef, circle];
      return circle;
    };
    if (type === 'direction') {
      clue.direction = clues.direction(trailSnap.exists ? trailSnap.data().points : [], nowMs);
      if (!clue.direction) throw new HttpsError('failed-precondition', 'Pas encore assez de recul pour donner une direction.');
      if (decoyed) clue.direction = powers.falseDirection(clue.direction);
    } else if (type === 'hotZone') {
      clue.circle = publicCircle(await frozen('clue-hot', schedule.diameterAt(elapsedMs, cfg)));
      clue.half = clues.halfOf(pos, clue.circle, Math.random() < 0.5);
      if (decoyed) clue.half = powers.falseHalf(clue.half);
    } else {
      // Faux cercle jamais enregistré : le suivant sera de nouveau juste.
      const at = decoyed ? powers.falsePosition(pos) : null;
      clue.circle = publicCircle(at
        ? schedule.makeCircle(at.lat, at.lng, 2 * clues.CLOSE_RADIUS_M)
        : await frozen('clue-close', 2 * clues.CLOSE_RADIUS_M));
      clue.expiresAt = nowMs + clues.CLOSE_VISIBLE_MS;
    }

    const next = {
      spent: (wallet.spent || 0) + clues.costOf(type, elapsedMs, cfg),
      last: { ...wallet.last, [type]: nowMs },
      clues: { ...wallet.clues, [type]: clue },
    };
    if (fresh) tx.set(...fresh);
    tx.set(walletRefOf(ref, uid), next);
    if (decoyed) tx.update(powersRefOf(ref), { armed: false });
    tx.set(countRefOf(ref), { bought: ((countSnap.exists && countSnap.data().bought) || 0) + 1 });
    return shopOf(next, elapsedMs, nowMs, cfg);
  });
});

// Le fugitif pose un leurre ou brouille la prochaine apparition (règles v0.8 §7).
exports.usePower = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const ref = gameRef(request.data && request.data.code);
  const power = request.data.power;
  if (power !== 'decoy' && power !== 'jam') throw new HttpsError('invalid-argument', 'Capacité inconnue.');
  const nowMs = Date.now();
  await settleDue(ref, nowMs);
  return db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game || game.status !== 'running') throw new HttpsError('failed-precondition', "La partie n'est pas en cours.");
    if (uid !== game.fugitiveUid) throw new HttpsError('permission-denied', 'Réservé au fugitif.');
    const cfg = schedule.configOf(game);
    const startedAtMs = game.startedAt.toMillis();
    const st = schedule.state(startedAtMs, nowMs, cfg);
    if (st.phase === 'over') throw new HttpsError('failed-precondition', 'La chasse est terminée.');
    const snap = await tx.get(powersRefOf(ref));
    const state = snap.exists ? snap.data() : {};
    let next;
    if (power === 'decoy') {
      const refused = powers.decoyRefusal(state);
      if (refused) throw new HttpsError('failed-precondition', refused);
      next = { ...state, decoys: (state.decoys || 0) + 1, armed: true };
    } else {
      const index = st.nextRevealAt ? schedule.revealOffsets(cfg).indexOf(st.nextRevealAt - startedAtMs) : null;
      const refused = powers.jamRefusal(state, { startedAtMs, nowMs, nextIndex: index });
      if (refused) throw new HttpsError('failed-precondition', refused);
      // Hors zone ou sans signal, les apparitions sont remplacées : le brouillage serait perdu.
      const f = await readFugitive((r) => tx.get(r), ref, game, nowMs);
      if (f.signal.currentMs || f.zone.currentMs > zone.GRACE_MS) {
        throw new HttpsError('failed-precondition', 'Impossible hors de la zone ou sans signal.');
      }
      if (!(await circleBefore(tx, ref, index))) {
        throw new HttpsError('failed-precondition', 'Aucun cercle à répéter pour le moment.');
      }
      next = { ...state, jams: [...(state.jams || []), { atMs: nowMs, index }] };
    }
    tx.set(powersRefOf(ref), next);
    return powers.summary(next, { startedAtMs, nowMs });
  });
});

// Dernier cercle d'apparition montré avant `index`, ou null.
async function circleBefore(tx, ref, index) {
  for (let i = index - 1; i >= 0; i--) {
    const snap = await tx.get(ref.collection('reveals').doc(String(i)));
    if (snap.exists) return snap.data();
  }
  return null;
}

// Apparition brouillée : le cercle précédent, figé au même endroit, agrandi de 100 m de diamètre.
async function jammedCircle(ref, index) {
  const revealRef = ref.collection('reveals').doc(String(index));
  return db.runTransaction(async (tx) => {
    const existing = await tx.get(revealRef);
    if (existing.exists) return existing.data();
    const previous = await circleBefore(tx, ref, index);
    if (!previous) return null;
    const c = { lat: previous.lat, lng: previous.lng, radiusM: previous.radiusM + powers.JAM_GROWTH_M };
    tx.set(revealRef, c);
    return c;
  });
}

// Seule porte d'accès au cercle du fugitif. Un chasseur n'obtient le cercle que
// pendant une fenêtre d'apparition, en continu quand le fugitif est hors zone depuis plus de
// 60 s, ou figé sur la dernière position connue quand le signal est perdu depuis 2 minutes ; le même cercle est servi à tous les chasseurs.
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
  const f = await readFugitive((r) => r.get(), ref, game, now);
  const sig = f.signal;
  base.prizePct = f.prizePct;
  base.signalLostMs = sig.totalMs;
  // Les chasseurs n'apprennent la sortie qu'une fois les 60 s de tolérance écoulées.
  const exposed = f.zone.currentMs > zone.GRACE_MS;
  if (isFugitive) base.outOfZoneMs = f.zone.totalMs;
  if (f.zoneState.since && (isFugitive || exposed)) base.outOfZoneSince = f.zoneState.since;

  // Le fugitif apprend qu'un indice a été acheté, sans savoir lequel ni par qui.
  if (isFugitive) {
    const [count, state] = await Promise.all([countRefOf(ref).get(), powersRefOf(ref).get()]);
    base.powers = powers.summary(state.exists ? state.data() : {}, { startedAtMs: game.startedAt.toMillis(), nowMs: now });
    base.cluesBought = count.exists ? count.data().bought : 0;
  } else {
    const wallet = await walletRefOf(ref, uid).get();
    base.shop = shopOf(wallet.exists ? wallet.data() : {}, now - game.startedAt.toMillis(), now, cfg);
  }

  // Signal perdu : ni apparition ni indice. Au-delà de la tolérance, les chasseurs voient
  // en continu la dernière position connue, figée.
  if (sig.currentMs) {
    base.signalLostSince = f.lastAtMs;
    if (isFugitive || sig.currentMs < signal.TOLERANCE_MS || !f.pos) return { ...base, circle: null };
    const diameterM = schedule.diameterAt(f.lastAtMs - game.startedAt.toMillis(), cfg);
    const c = await frozenCircle(ref, `lost-${f.lastAtMs}`, async () => ({ pos: f.pos, diameterM }));
    return { ...base, circle: null, lastKnown: { ...publicCircle(c), at: f.lastAtMs } };
  }

  // Hors zone au-delà de la tolérance : le cercle reste affiché, à la place des apparitions.
  if (exposed && !isFugitive && f.pos) {
    const c = await zoneCircle(ref, f.zoneState.since, f.pos, schedule.diameterAt(now - game.startedAt.toMillis(), cfg));
    return { ...base, circle: null, zoneCircle: publicCircle(c) };
  }

  if (!st.current) return { ...base, circle: null };
  base.revealStartsAt = st.current.startsAt;
  base.revealEndsAt = st.current.endsAt;
  const powersSnap = await powersRefOf(ref).get();
  const jammed = powers.isJammed(powersSnap.data(), st.current.index);
  if (jammed) base.jammed = true;
  if (isFugitive) return { ...base, circle: null };
  if (jammed) {
    const c = await jammedCircle(ref, st.current.index);
    if (c) return { ...base, circle: publicCircle(c) };
    delete base.jammed;
  }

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

// Compte les coupures et les sorties de zone du fugitif : sans ce déclencheur, elles seraient
// oubliées si personne n'avait interrogé le serveur entre-temps.
exports.trackSignal = onDocumentWritten({ ...opts, document: 'games/{code}/positions/{uid}' }, async (event) => {
  const { before, after } = event.data;
  if (!after.exists) return;
  const ref = db.collection('games').doc(event.params.code);
  await db.runTransaction(async (tx) => {
    const game = (await tx.get(ref)).data();
    if (!game || game.status !== 'running' || event.params.uid !== game.fugitiveUid) return;
    const [zoneSnap, trailSnap] = await Promise.all([tx.get(zoneRefOf(ref)), tx.get(trailRefOf(ref))]);
    const previous = before.exists ? before.data() : null;
    const current = after.data();
    const atMs = current.at.toMillis();
    const huntEndsAtMs = huntEndsAtOf(game);
    const oldZone = zoneSnap.exists ? zoneSnap.data() : {};
    // Sans zone : partie lancée avant cette version.
    const newZone = game.zone && atMs < huntEndsAtMs
      ? zone.track(oldZone, { outside: zone.isOutside(current, game.zone), atMs })
      : oldZone;

    const fromMs = previous ? previous.at.toMillis() : game.startedAt.toMillis();
    const gap = signal.status({ gaps: game.signal && game.signal.gaps, lastAtMs: fromMs, nowMs: atMs, huntEndsAtMs });
    // La coupure qui vient de se refermer est ajoutée à la partie avant le bilan.
    const gaps = { ...(game.signal && game.signal.gaps), ...(gap.currentMs ? { [fromMs]: gap.currentMs } : {}) };
    const f = assess({ ...game, signal: { gaps } }, current, newZone, atMs);

    if (gap.currentMs) tx.update(ref, { [`signal.gaps.${fromMs}`]: gap.currentMs });
    if (newZone !== oldZone) tx.set(zoneRefOf(ref), newZone);
    const point = { lat: current.lat, lng: current.lng, atMs };
    tx.set(trailRefOf(ref), { points: clues.addToTrail(trailSnap.exists ? trailSnap.data().points : [], point) });
    // Reconnexion ou retour après 5 minutes cumulées : trop tard. Une capture restée sans
    // réponse est laissée à settleDue.
    const c = game.capture;
    const due = [
      { atMs: gap.disqualifiedAtMs, cause: signal.causeFor(previous && previous.battery) },
      { atMs: f.zone.disqualifiedAtMs, cause: 'out-of-zone' },
    ].filter((d) => d.atMs !== null).sort((a, b) => a.atMs - b.atMs)[0];
    if (!due || (c && c.state === 'pending')) return;
    finish(tx, ref, due.cause, { endedAtMs: due.atMs, prizePct: prizePct([...gap.penalized, ...f.zone.penalized], due.atMs) });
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
    const f = await readFugitive((r) => tx.get(r), ref, game, endedAtMs);
    return finish(tx, ref, cause, { endedAtMs, prizePct: f.prizePct });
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

// Efface tout ce qui désigne un joueur. Sans effet la seconde fois.
// Parcourt toutes les parties : suffisant pour un petit groupe.
async function purge(uid) {
  const mine = ['players', 'positions', 'tokens', 'wallets', 'alerts'];
  for (const ref of await db.collection('games').listDocuments()) {
    const [gameSnap, ...docs] = await db.getAll(ref, ...mine.map((c) => ref.collection(c).doc(uid)));
    const game = gameSnap.data() || {};
    const found = docs.filter((d) => d.exists);
    if (!found.length && game.hostUid !== uid && game.fugitiveUid !== uid) continue;
    const todo = gameSnap.exists ? account.cleanGame(game, uid, FieldValue.delete()) : { patch: {} };
    if (todo.remove) {
      await db.recursiveDelete(ref);
      continue;
    }
    await Promise.all(found.map((d) => d.ref.delete()));
    // Fugitif : l'historique et les cercles viennent de ses positions.
    if (game.fugitiveUid === uid) {
      await Promise.all([db.recursiveDelete(ref.collection('server')), db.recursiveDelete(ref.collection('reveals'))]);
    }
    if (Object.keys(todo.patch).length) await ref.update(todo.patch);
  }
  await db.collection('users').doc(uid).delete();
}

// Suppression demandée depuis l'appli : les données, puis le compte.
exports.deleteAccount = onCall(opts, async (request) => {
  const uid = requireAuth(request);
  const nowMs = Date.now();
  for (const ref of await db.collection('games').listDocuments()) {
    const [gameSnap, meSnap] = await db.getAll(ref, ref.collection('players').doc(uid));
    const game = gameSnap.data();
    if (game && game.status === 'running' && account.blocks(game, { isPlayer: meSnap.exists, nowMs, huntEndsAtMs: huntEndsAtOf(game) })) {
      throw new HttpsError('failed-precondition', `Tu joues dans la partie ${ref.id} : attends qu'elle soit finie.`);
    }
  }
  await purge(uid);
  await getAuth().deleteUser(uid);
  return { ok: true };
});

// Compte supprimé à la main dans la console (demande reçue par la page web) : mêmes effacements.
exports.purgeDeletedAccount = functionsV1.region('europe-west1').auth.user().onDelete((user) => purge(user.uid));

// Efface positions, historique, cercles, achats, alertes et jetons d'une partie finie, ainsi que
// sa zone (une adresse). Restent les joueurs et le résultat.
async function purgeGame(ref) {
  await Promise.all(['positions', 'server', 'reveals', 'wallets', 'alerts', 'tokens']
    .map((name) => db.recursiveDelete(ref.collection(name))));
  await ref.update({ purged: true, zone: FieldValue.delete() });
}

exports.purgeEndedGame = onDocumentWritten({ ...opts, document: 'games/{code}' }, async (event) => {
  const { before, after } = event.data;
  if (retention.purgeAtEnd(before.data(), after.data())) await purgeGame(after.ref);
});

// Toutes les heures : clôt les parties que plus personne n'interroge, et efface ce qui doit
// l'être (parties après une alerte, ou effacement manqué).
exports.sweepGames = onSchedule({ ...opts, schedule: 'every 60 minutes' }, async () => {
  for (const ref of await db.collection('games').listDocuments()) {
    try {
      const game = (await ref.get()).data();
      if (!game) continue;
      const nowMs = Date.now();
      const huntEndsAtMs = game.startedAt ? huntEndsAtOf(game) : 0;
      const endedAtMs = game.result ? game.result.endedAt.toMillis() : 0;
      const action = retention.sweepAction(game, { nowMs, huntEndsAtMs, endedAtMs });
      // La clôture déclenche purgeEndedGame.
      if (action === 'close' && !(await settleDue(ref, nowMs))) await settleTimeUp(ref, nowMs, huntEndsAtMs);
      if (action === 'purge') await purgeGame(ref);
    } catch (e) {
      console.error(`Partie ${ref.id} non traitée`, e);
    }
  }
});
