'use strict';

// Calendrier des apparitions du cercle (règles du jeu v0.3, section 5).
// Valeurs de départ, à ajuster après les premiers tests.
// Durée de la chasse et intervalle entre apparitions : saisis à la création de la partie.
const DEFAULTS = { huntMin: 90, revealEveryMin: 10 };
const BOUNDS = { huntMin: [20, 240], revealEveryMin: [5, 30] }; // minutes, entiers

// Valide la config d'une partie (entiers dans les bornes). Renvoie un message d'erreur ou null.
function validateConfig(cfg) {
  for (const key of Object.keys(BOUNDS)) {
    const v = cfg[key];
    const [lo, hi] = BOUNDS[key];
    if (!Number.isInteger(v) || v < lo || v > hi) return `${key} doit être un entier entre ${lo} et ${hi}.`;
  }
  return null;
}

// Config en ms d'une partie ; les parties anciennes sans paramètres prennent les valeurs par défaut.
function configOf(game) {
  const g = game || {};
  const huntMin = g.huntMin === undefined ? DEFAULTS.huntMin : g.huntMin;
  const revealEveryMin = g.revealEveryMin === undefined ? DEFAULTS.revealEveryMin : g.revealEveryMin;
  const err = validateConfig({ huntMin, revealEveryMin });
  if (err) throw new Error(err);
  const huntMs = huntMin * MIN;
  return { huntMs, revealEveryMs: revealEveryMin * MIN, lastQuarterMs: Math.min(LAST_QUARTER_MS, huntMs / 3) };
}

const MIN = 60 * 1000;
const HEAD_START_MS = 10 * MIN; // avance du fugitif
const LAST_QUARTER_MS = 15 * MIN; // plafonné au tiers de la chasse si elle est courte
const REVEAL_EVERY_LAST_MS = 5 * MIN;
const REVEAL_WINDOW_MS = 30 * 1000; // durée d'affichage du cercle

// Diamètre du cercle : ~300 m au début, 250 m à mi-partie, 150 m le dernier quart d'heure.
function diameterAt(huntElapsedMs, cfg = configOf()) {
  if (huntElapsedMs >= cfg.huntMs - cfg.lastQuarterMs) return 150;
  if (huntElapsedMs >= cfg.huntMs / 2) return 250;
  return 300;
}

// Instants d'apparition, en ms depuis le début de la chasse (fin de l'avance).
function revealOffsets(cfg = configOf()) {
  const out = [];
  const lastQuarterStart = cfg.huntMs - cfg.lastQuarterMs;
  let t = 0;
  for (; t < lastQuarterStart; t += cfg.revealEveryMs) out.push(t);
  for (t = lastQuarterStart; t < cfg.huntMs; t += REVEAL_EVERY_LAST_MS) out.push(t);
  return out;
}

// État du calendrier à l'instant nowMs pour une partie lancée à startedAtMs.
// -> { phase: 'headstart'|'hunt'|'over', current?: {index, startsAt, endsAt, diameterM}, nextRevealAt? }
function state(startedAtMs, nowMs, cfg = configOf()) {
  const huntStart = startedAtMs + HEAD_START_MS;
  const huntEnd = huntStart + cfg.huntMs;
  if (nowMs >= huntEnd) return { phase: 'over', huntEndsAt: huntEnd };
  const offsets = revealOffsets(cfg);
  const phase = nowMs < huntStart ? 'headstart' : 'hunt';
  let current = null;
  let nextRevealAt = null;
  offsets.forEach((off, index) => {
    const startsAt = huntStart + off;
    if (nowMs >= startsAt && nowMs < startsAt + REVEAL_WINDOW_MS) {
      current = { index, startsAt, endsAt: startsAt + REVEAL_WINDOW_MS, diameterM: diameterAt(off, cfg) };
    } else if (startsAt > nowMs && nextRevealAt === null) {
      nextRevealAt = startsAt;
    }
  });
  return { phase, huntEndsAt: huntEnd, current, nextRevealAt };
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
  state, makeCircle, diameterAt, revealOffsets, validateConfig, configOf,
  DEFAULTS, BOUNDS, HEAD_START_MS, REVEAL_WINDOW_MS,
};
