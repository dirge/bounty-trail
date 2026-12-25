'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { validateZone, isOutside, track, status, MIN_RADIUS_M, MAX_RADIUS_M } = require('./zone');
const { prizePct } = require('./prize');

const zone = { lat: 48.85, lng: 2.35, radiusM: 750 };

test('zone valide, bornes du rayon comprises', () => {
  for (const radiusM of [MIN_RADIUS_M, 750, MAX_RADIUS_M]) {
    assert.strictEqual(validateZone({ ...zone, radiusM }), null);
  }
});

test('zone absente', () => {
  assert.match(validateZone(undefined), /Définis/);
});

test('zone invalide', () => {
  for (const bad of [{ radiusM: 249 }, { radiusM: 1501 }, { radiusM: '750' }, { lat: 91 }, { lng: -181 }, { lat: undefined }, { radiusM: NaN }]) {
    assert.match(validateZone({ ...zone, ...bad }), /invalide/, JSON.stringify(bad));
  }
});

const s = 1000;
const min = 60 * s;
const T = 1000000000;
const hunt = { huntEndsAtMs: T + 90 * min };
const at = (state, elapsedMs, extra = {}) => status(state, { ...hunt, nowMs: T + elapsedMs, ...extra });
// Suite de positions [instant après T, dehors].
const follow = (...steps) => steps.reduce((st, [ms, outside]) => track(st, { outside, atMs: T + ms }), {});

test('hors zone seulement au-delà de la précision du GPS', () => {
  const north = (m, accuracy) => ({ lat: zone.lat + m / 111195, lng: zone.lng, accuracy });
  assert.strictEqual(isOutside(north(740, 0), zone), false);
  assert.strictEqual(isOutside(north(760, 0), zone), true);
  assert.strictEqual(isOutside(north(780, 40), zone), false);
  assert.strictEqual(isOutside(north(800, 40), zone), true);
});

test('une sortie court jusqu’à la position reçue dans la zone, même sans nouvelles', () => {
  const out = follow([0, true]);
  assert.strictEqual(at(out, 3 * min).totalMs, 3 * min);
  const back = follow([0, true], [90 * s, false]);
  assert.strictEqual(at(back, 30 * min).totalMs, 90 * s);
  assert.strictEqual(at(back, 30 * min).currentMs, 0);
});

test('60 s tolérées à chaque sortie, puis -10 % par minute', () => {
  const state = follow([0, true], [60 * s, false], [10 * min, true], [12 * min, false]);
  const r = at(state, 20 * min);
  assert.strictEqual(r.totalMs, 3 * min);
  assert.strictEqual(prizePct(r.penalized), 90);
});

test('disqualifié à 5 minutes cumulées, tolérances comprises', () => {
  const state = follow([0, true], [2 * min, false], [10 * min, true]);
  assert.strictEqual(at(state, 13 * min - s).disqualifiedAtMs, null);
  const r = at(state, 40 * min);
  assert.strictEqual(r.disqualifiedAtMs, T + 13 * min);
  assert.strictEqual(r.totalMs, 5 * min);
  assert.strictEqual(prizePct(r.penalized), 70);
});

test('retour après les 5 minutes : la disqualification reste', () => {
  const r = at(follow([0, true], [6 * min, false]), 7 * min);
  assert.strictEqual(r.disqualifiedAtMs, T + 5 * min);
});

test('la fin de la chasse arrête le décompte', () => {
  const r = at(follow([0, true]), 20 * min, { huntEndsAtMs: T + 3 * min });
  assert.strictEqual(r.totalMs, 3 * min);
  assert.strictEqual(r.disqualifiedAtMs, null);
});

test('une position plus ancienne est ignorée', () => {
  const state = follow([60 * s, false]);
  assert.strictEqual(track(state, { outside: true, atMs: T }), state);
});

test('pénalités simultanées : une minute ne compte qu’une fois', () => {
  assert.strictEqual(prizePct([[0, 2 * min], [min, 3 * min]]), 70);
  assert.strictEqual(prizePct([[0, 3 * min], [min, 2 * min]]), 70);
  assert.strictEqual(prizePct([[0, min], [2 * min, 3 * min]]), 80);
  assert.strictEqual(prizePct([[0, 30 * min]]), 0);
  assert.strictEqual(prizePct([[0, 5 * min]], 2 * min), 80);
});
