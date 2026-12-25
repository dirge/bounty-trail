'use strict';

// Perte de signal du fugitif (règles du jeu v0.6, section 9). Logique pure, sans Firebase.
// Une coupure commence à la dernière position reçue. Elle ne compte que si elle dépasse 90 s ;
// ses 2 premières minutes sont tolérées (à chaque coupure), puis la prime baisse. À 5 minutes
// cumulées sur la partie, le fugitif est disqualifié.
const LOST_AFTER_MS = 90 * 1000;
const TOLERANCE_MS = 2 * 60 * 1000;
const MAX_LOST_MS = 5 * 60 * 1000;
const BREAKDOWN_BATTERY_PCT = 5;
const { prizePct } = require('./prize');

// Coupures déjà refermées : { [débutMs]: duréeMs }. La clé évite de compter deux fois la
// même coupure (événement Firestore livré deux fois, ou coupure relue avant enregistrement).

// État du signal à l'instant nowMs, la dernière position datant de lastAtMs (le lancement
// de la partie s'il n'y en a aucune). La fin de la chasse arrête le décompte.
// -> { currentMs, totalMs, prizePct, penalized: [[de, à]], disqualifiedAtMs }
//    prizePct : pour le signal seul ; `penalized` sert à le combiner avec la sortie de zone.
//    currentMs : durée de la coupure en cours, 0 tant que le signal n'est pas perdu.
function status({ gaps = {}, lastAtMs, nowMs, huntEndsAtMs }) {
  const past = Object.entries(gaps).filter(([start]) => Number(start) !== lastAtMs);
  const closed = past.map(([, ms]) => ms);
  const closedMs = closed.reduce((a, b) => a + b, 0);
  const until = Math.min(nowMs, huntEndsAtMs);
  let currentMs = until - lastAtMs > LOST_AFTER_MS ? until - lastAtMs : 0;
  let disqualifiedAtMs = null;
  if (currentMs && closedMs + currentMs >= MAX_LOST_MS) {
    // Jamais avant que le signal soit déclaré perdu.
    currentMs = Math.max(LOST_AFTER_MS, MAX_LOST_MS - closedMs);
    disqualifiedAtMs = lastAtMs + currentMs;
    if (disqualifiedAtMs >= huntEndsAtMs) disqualifiedAtMs = null; // la chasse a fini avant
  }
  const penalized = [...past.map(([start, ms]) => [Number(start), ms]), [lastAtMs, currentMs]]
    .filter(([, ms]) => ms > TOLERANCE_MS)
    .map(([start, ms]) => [start + TOLERANCE_MS, start + ms]);
  return { currentMs, totalMs: closedMs + currentMs, prizePct: prizePct(penalized), penalized, disqualifiedAtMs };
}

// Panne ou faute, d'après la batterie de la dernière position reçue (inconnue = faute).
function causeFor(battery) {
  return typeof battery === 'number' && battery < BREAKDOWN_BATTERY_PCT ? 'signal-breakdown' : 'signal-fault';
}

module.exports = { status, causeFor, LOST_AFTER_MS, TOLERANCE_MS, MAX_LOST_MS };
