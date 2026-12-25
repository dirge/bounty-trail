'use strict';

// Zone de jeu (règles du jeu v0.6, sections 9 et 10) : un cercle défini par l'organisateur
// avant la partie, et les sorties du fugitif. Logique pure, sans Firebase.
// Une sortie commence à la première position reçue hors zone et finit à la première reçue
// dedans : couper son téléphone dehors n'arrête pas le décompte. Les 60 premières secondes de
// chaque sortie sont tolérées, puis la prime baisse. À 5 minutes cumulées (tolérances
// comprises), le fugitif est disqualifié.
// Bornes identiques à firestore.rules et à zoneRadiusRange dans lib/services/game_service.dart.
const MIN_RADIUS_M = 250;
const MAX_RADIUS_M = 1500;
const GRACE_MS = 60 * 1000;
const MAX_OUT_MS = 5 * 60 * 1000;

const within = (v, min, max) => typeof v === 'number' && v >= min && v <= max;

// null si la zone est utilisable, sinon le message à afficher.
function validateZone(zone) {
  if (!zone) return 'Définis la zone de jeu.';
  if (!within(zone.lat, -90, 90) || !within(zone.lng, -180, 180) || !within(zone.radiusM, MIN_RADIUS_M, MAX_RADIUS_M)) {
    return 'Zone de jeu invalide, définis-la à nouveau.';
  }
  return null;
}

// Distance en mètres (haversine).
function distanceM(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const h = Math.sin(rad(b.lat - a.lat) / 2) ** 2
    + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(h));
}

// Hors zone seulement si la précision du GPS ne laisse pas de doute.
function isOutside(pos, zone) {
  return distanceM(pos, zone) - (pos.accuracy || 0) > zone.radiusM;
}

// Suivi des sorties : { since: début de la sortie en cours ou null, exits: { [débutMs]: duréeMs },
// lastAtMs: dernière position prise en compte }. Renvoie le suivi après la position reçue à
// atMs, ou le même si elle est plus ancienne (événements Firestore livrés en désordre).
function track(state = {}, { outside, atMs }) {
  if (state.lastAtMs >= atMs) return state;
  const exits = { ...state.exits };
  let since = state.since || null;
  if (outside && !since) since = atMs;
  if (!outside && since) {
    exits[since] = atMs - since;
    since = null;
  }
  return { since, exits, lastAtMs: atMs };
}

// -> { currentMs, totalMs, penalized: [[de, à]], disqualifiedAtMs }
function status(state = {}, { nowMs, huntEndsAtMs }) {
  const since = state.since || null;
  const closed = Object.entries(state.exits || {}).map(([start, ms]) => [Number(start), ms]).sort((a, b) => a[0] - b[0]);
  const all = since ? [...closed, [since, Math.max(0, Math.min(nowMs, huntEndsAtMs) - since)]] : closed;
  let totalMs = 0;
  let disqualifiedAtMs = null;
  const penalized = [];
  for (const [start, ms] of all) {
    const counted = Math.min(ms, MAX_OUT_MS - totalMs); // rien ne compte après la disqualification
    totalMs += counted;
    if (counted > GRACE_MS) penalized.push([start + GRACE_MS, start + counted]);
    if (totalMs >= MAX_OUT_MS && start + counted < huntEndsAtMs) {
      disqualifiedAtMs = start + counted;
      break;
    }
  }
  const currentMs = since ? all[all.length - 1][1] : 0;
  return { currentMs, totalMs, penalized, disqualifiedAtMs };
}

module.exports = {
  validateZone, distanceM, isOutside, track, status, MIN_RADIUS_M, MAX_RADIUS_M, GRACE_MS, MAX_OUT_MS,
};
