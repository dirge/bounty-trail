'use strict';

// Calendrier des apparitions du cercle (règles du jeu v0.3, section 5).
// Valeurs de départ, à ajuster après les premiers tests.
const MIN = 60 * 1000;
const HEAD_START_MS = 10 * MIN; // avance du fugitif
const HUNT_MS = 90 * MIN; // durée de la chasse
const LAST_QUARTER_MS = 15 * MIN;
const REVEAL_EVERY_MS = 10 * MIN;
const REVEAL_EVERY_LAST_MS = 5 * MIN;
const REVEAL_WINDOW_MS = 30 * 1000; // durée d'affichage du cercle

// Diamètre du cercle : ~300 m au début, 250 m à mi-partie, 150 m le dernier quart d'heure.
function diameterAt(huntElapsedMs) {
  if (huntElapsedMs >= HUNT_MS - LAST_QUARTER_MS) return 150;
  if (huntElapsedMs >= HUNT_MS / 2) return 250;
  return 300;
}

// Instants d'apparition, en ms depuis le début de la chasse (fin de l'avance).
function revealOffsets() {
  const out = [];
  const lastQuarterStart = HUNT_MS - LAST_QUARTER_MS;
  let t = 0;
  for (; t < lastQuarterStart; t += REVEAL_EVERY_MS) out.push(t);
  for (t = lastQuarterStart; t < HUNT_MS; t += REVEAL_EVERY_LAST_MS) out.push(t);
  return out;
}

// État du calendrier à l'instant nowMs pour une partie lancée à startedAtMs.
// -> { phase: 'headstart'|'hunt'|'over', current?: {index, startsAt, endsAt, diameterM}, nextRevealAt? }
function state(startedAtMs, nowMs) {
  const huntStart = startedAtMs + HEAD_START_MS;
  const huntEnd = huntStart + HUNT_MS;
  if (nowMs >= huntEnd) return { phase: 'over', huntEndsAt: huntEnd };
  const offsets = revealOffsets();
  const phase = nowMs < huntStart ? 'headstart' : 'hunt';
  let current = null;
  let nextRevealAt = null;
  offsets.forEach((off, index) => {
    const startsAt = huntStart + off;
    if (nowMs >= startsAt && nowMs < startsAt + REVEAL_WINDOW_MS) {
      current = { index, startsAt, endsAt: startsAt + REVEAL_WINDOW_MS, diameterM: diameterAt(off) };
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

module.exports = { state, makeCircle, diameterAt, revealOffsets, HEAD_START_MS, HUNT_MS, REVEAL_WINDOW_MS };
