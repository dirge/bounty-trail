'use strict';

// Points et indices (règles du jeu v0.7, section 6). Logique pure, sans Firebase.
const { distanceM } = require('./zone');

const MIN = 60 * 1000;
const START_POINTS = 20;
const POINTS_EVERY_MS = 5 * MIN;
const POINTS_EACH = 10;
const TYPES = {
  direction: { cost: 15, cooldownMs: 3 * MIN },
  hotZone: { cost: 25, cooldownMs: 5 * MIN },
  close: { cost: 40, cooldownMs: 10 * MIN }, // très petit cercle, à la place de la position exacte
};
const CLOSE_RADIUS_M = 30;
const CLOSE_VISIBLE_MS = 10 * 1000;
const DIRECTION_SPAN_MS = 5 * MIN;
const DIRECTION_MIN_SPAN_MS = MIN;
const STILL_M = 30;
const SECTORS = ['nord', 'nord-est', 'est', 'sud-est', 'sud', 'sud-ouest', 'ouest', 'nord-ouest'];

const pointsOf = (elapsedMs, spent = 0) => START_POINTS + POINTS_EACH * Math.floor(elapsedMs / POINTS_EVERY_MS) - spent;

// Moitié prix au dernier quart d'heure (cfg : schedule.configOf).
function costOf(type, elapsedMs, cfg) {
  const { cost } = TYPES[type];
  return elapsedMs >= cfg.huntMs - cfg.lastQuarterMs ? Math.ceil(cost / 2) : cost;
}

// Ce que le chasseur peut acheter. wallet : { spent, last: { [type]: achatMs } }.
function offers(wallet, elapsedMs, cfg) {
  const last = (wallet && wallet.last) || {};
  return Object.fromEntries(Object.entries(TYPES).map(([type, t]) => [type, {
    cost: costOf(type, elapsedMs, cfg),
    readyAt: last[type] ? last[type] + t.cooldownMs : 0,
  }]));
}

// Message de refus, ou null si l'achat est permis.
function refusal(type, { wallet, elapsedMs, nowMs, cfg }) {
  if (!Object.hasOwn(TYPES, type)) return 'Indice inconnu.';
  const o = offers(wallet, elapsedMs, cfg)[type];
  if (nowMs < o.readyAt) return 'Cet indice n’est pas encore de nouveau disponible.';
  if (pointsOf(elapsedMs, wallet && wallet.spent) < o.cost) return 'Pas assez de points.';
  return null;
}

// Historique des positions du fugitif : les 6 dernières minutes, dans l'ordre.
function addToTrail(trail = [], point) {
  const all = [...trail.filter((p) => p.atMs !== point.atMs), point].sort((a, b) => a.atMs - b.atMs);
  const from = all[all.length - 1].atMs - DIRECTION_SPAN_MS - MIN;
  return all.filter((p) => p.atMs >= from);
}

// Direction du déplacement sur les 5 dernières minutes : un des 8 secteurs, 'immobile', ou null
// s'il n'y a pas assez de recul.
function direction(trail = [], nowMs) {
  const recent = trail.filter((p) => p.atMs >= nowMs - DIRECTION_SPAN_MS);
  const first = recent[0];
  const last = recent[recent.length - 1];
  if (!first || last.atMs - first.atMs < DIRECTION_MIN_SPAN_MS) return null;
  if (distanceM(first, last) < STILL_M) return 'immobile';
  const east = (last.lng - first.lng) * Math.cos((first.lat * Math.PI) / 180);
  const degrees = (Math.atan2(east, last.lat - first.lat) * 180) / Math.PI;
  return SECTORS[(Math.round(degrees / 45) + 8) % 8];
}

// Moitié du cercle contenant la position, selon une coupure nord/sud ou est/ouest.
function halfOf(pos, circle, northSouth) {
  if (northSouth) return pos.lat >= circle.lat ? 'nord' : 'sud';
  return pos.lng >= circle.lng ? 'est' : 'ouest';
}

module.exports = {
  TYPES, SECTORS, CLOSE_RADIUS_M, CLOSE_VISIBLE_MS, pointsOf, costOf, offers, refusal, addToTrail, direction, halfOf,
};
