'use strict';

// Leurres et brouillages du fugitif (règles du jeu v0.8, section 7). Logique pure, sans Firebase.
// État : { decoys: nombre posés, armed: un leurre attend le prochain achat,
//          jams: [{ atMs, index }] (index de l'apparition brouillée) }.
const { SECTORS } = require('./clues');

const DECOYS = 3;
const JAMS = 2;
const JAM_SLICE_MS = 30 * 60 * 1000; // un brouillage par tranche de 30 min de chasse
const JAM_GROWTH_M = 50; // rayon : +100 m de diamètre
const FALSE_MIN_M = 100;
const FALSE_MAX_M = 200;

// Ce que le fugitif voit de ses capacités. startedAtMs : lancement de la partie.
function summary(state = {}, { startedAtMs, nowMs }) {
  const jams = state.jams || [];
  const slice = (atMs) => Math.floor((atMs - startedAtMs) / JAM_SLICE_MS);
  const usedNow = jams.some((j) => slice(j.atMs) === slice(nowMs));
  return {
    decoysLeft: DECOYS - (state.decoys || 0),
    armed: !!state.armed,
    jamsLeft: JAMS - jams.length,
    jamReadyAt: usedNow ? startedAtMs + (slice(nowMs) + 1) * JAM_SLICE_MS : 0,
  };
}

function decoyRefusal(state = {}) {
  if (state.armed) return 'Un leurre attend déjà le prochain indice.';
  if ((state.decoys || 0) >= DECOYS) return 'Plus de leurre disponible.';
  return null;
}

// nextIndex : apparition visée, null s'il n'en reste plus.
function jamRefusal(state = {}, { startedAtMs, nowMs, nextIndex }) {
  const s = summary(state, { startedAtMs, nowMs });
  if (s.jamsLeft <= 0) return 'Plus de brouillage disponible.';
  if ((state.jams || []).some((j) => j.index === nextIndex)) return 'La prochaine apparition est déjà brouillée.';
  if (s.jamReadyAt) return 'Un seul brouillage par tranche de 30 minutes.';
  if (nextIndex === null) return 'Ton cercle n’apparaîtra plus.';
  return null;
}

const isJammed = (state, index) => !!state && (state.jams || []).some((j) => j.index === index);

// Direction trompeuse : à l'opposé, à un secteur près ; au hasard si le fugitif est immobile.
function falseDirection(direction, rand = Math.random) {
  const real = SECTORS.indexOf(direction);
  if (real < 0) return SECTORS[Math.floor(rand() * SECTORS.length)];
  return SECTORS[(real + 3 + Math.floor(rand() * 3)) % SECTORS.length];
}

const falseHalf = (half) => ({ nord: 'sud', sud: 'nord', est: 'ouest', ouest: 'est' })[half];

// Faux endroit proche (100 à 200 m), pour le cercle serré.
function falsePosition({ lat, lng }, rand = Math.random) {
  const angle = rand() * 2 * Math.PI;
  const dist = FALSE_MIN_M + rand() * (FALSE_MAX_M - FALSE_MIN_M);
  return {
    lat: lat + (dist * Math.cos(angle)) / 111320,
    lng: lng + (dist * Math.sin(angle)) / (111320 * Math.cos((lat * Math.PI) / 180)),
  };
}

module.exports = {
  summary, decoyRefusal, jamRefusal, isJammed, falseDirection, falseHalf, falsePosition,
  DECOYS, JAMS, JAM_GROWTH_M, FALSE_MIN_M, FALSE_MAX_M,
};
