'use strict';

// Calendrier des apparitions du cercle (règles du jeu v0.11, section 5).
// Valeurs par défaut, toutes réglables à la création de la partie. Durées entières ; diamètres
// en mètres : première moitié, seconde moitié, dernier quart d'heure.
const DEFAULTS = {
  huntMin: 90, revealEveryMin: 10, lastRevealEveryMin: 3, revealSec: 15,
  diameter1M: 300, diameter2M: 200, diameter3M: 100,
};
// Mêmes bornes dans firestore.rules et lib/services/game_service.dart.
const BOUNDS = {
  huntMin: [20, 240], revealEveryMin: [5, 30], lastRevealEveryMin: [2, 30], revealSec: [5, 60],
  diameter1M: [50, 1000], diameter2M: [50, 1000], diameter3M: [50, 1000],
};

// Réglages d'une partie ; ceux qu'elle ne précise pas prennent la valeur par défaut.
function settingsOf(game) {
  const g = game || {};
  return Object.fromEntries(Object.keys(DEFAULTS).map((k) => [k, g[k] === undefined ? DEFAULTS[k] : g[k]]));
}

// Valide des réglages complets (entiers dans les bornes). Renvoie un message d'erreur ou null.
function validateConfig(settings) {
  for (const key of Object.keys(BOUNDS)) {
    const v = settings[key];
    const [lo, hi] = BOUNDS[key];
    if (!Number.isInteger(v) || v < lo || v > hi) return `${key} doit être un entier entre ${lo} et ${hi}.`;
  }
  return null;
}

// Config d'une partie, durées en ms.
function configOf(game) {
  const s = settingsOf(game);
  const err = validateConfig(s);
  if (err) throw new Error(err);
  const huntMs = s.huntMin * MIN;
  return {
    huntMs,
    revealEveryMs: s.revealEveryMin * MIN,
    lastRevealEveryMs: s.lastRevealEveryMin * MIN,
    revealMs: s.revealSec * 1000,
    diametersM: [s.diameter1M, s.diameter2M, s.diameter3M],
    lastQuarterMs: Math.min(LAST_QUARTER_MS, huntMs / 3),
  };
}

const MIN = 60 * 1000;
const LAST_QUARTER_MS = 15 * MIN; // plafonné au tiers de la chasse si elle est courte

// Diamètre du cercle selon le temps de chasse écoulé.
function diameterAt(huntElapsedMs, cfg = configOf()) {
  const [first, second, last] = cfg.diametersM;
  if (huntElapsedMs >= cfg.huntMs - cfg.lastQuarterMs) return last;
  if (huntElapsedMs >= cfg.huntMs / 2) return second;
  return first;
}

// Instants d'apparition, en ms depuis le lancement de la partie.
function revealOffsets(cfg = configOf()) {
  const out = [];
  const lastQuarterStart = cfg.huntMs - cfg.lastQuarterMs;
  let t = 0;
  for (; t < lastQuarterStart; t += cfg.revealEveryMs) out.push(t);
  for (t = lastQuarterStart; t < cfg.huntMs; t += cfg.lastRevealEveryMs) out.push(t);
  return out;
}

// État du calendrier à l'instant nowMs pour une partie lancée à startedAtMs.
// -> { phase: 'hunt'|'over', current?: {index, startsAt, endsAt, diameterM}, nextRevealAt? }
function state(startedAtMs, nowMs, cfg = configOf()) {
  const huntStart = startedAtMs; // pas d'avance du fugitif : la chasse commence au lancement
  const huntEnd = huntStart + cfg.huntMs;
  if (nowMs >= huntEnd) return { phase: 'over', huntEndsAt: huntEnd };
  const offsets = revealOffsets(cfg);
  let current = null;
  let nextRevealAt = null;
  offsets.forEach((off, index) => {
    const startsAt = huntStart + off;
    if (nowMs >= startsAt && nowMs < startsAt + cfg.revealMs) {
      current = { index, startsAt, endsAt: startsAt + cfg.revealMs, diameterM: diameterAt(off, cfg) };
    } else if (startsAt > nowMs && nextRevealAt === null) {
      nextRevealAt = startsAt;
    }
  });
  return { phase: 'hunt', huntEndsAt: huntEnd, current, nextRevealAt };
}

// Cercle contenant la position du fugitif, sans qu'elle en soit le centre.
// rand() renvoie un nombre dans [0, 1) (injectable pour les tests).
function makeCircle(lat, lng, diameterM, rand = Math.random) {
  const radiusM = diameterM / 2;
  const angle = rand() * 2 * Math.PI;
  const dist = radiusM * 0.7 * Math.sqrt(rand()); // décalage ≤ 70 % du rayon
  const dLat = (dist * Math.cos(angle)) / 111320;
  const dLng = (dist * Math.sin(angle)) / (111320 * Math.cos((lat * Math.PI) / 180));
  return { lat: lat + dLat, lng: lng + dLng, radiusM };
}

module.exports = {
  state, makeCircle, diameterAt, revealOffsets, settingsOf, validateConfig, configOf,
  DEFAULTS, BOUNDS,
};
