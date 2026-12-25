'use strict';
const test = require('node:test');
const assert = require('node:assert');
const c = require('./clues');
const { configOf } = require('./schedule');

const min = 60 * 1000;
const cfg = configOf({ huntMin: 90 });

test('20 points au départ, puis 10 toutes les 5 minutes', () => {
  assert.strictEqual(c.pointsOf(0), 20);
  assert.strictEqual(c.pointsOf(5 * min - 1), 20);
  assert.strictEqual(c.pointsOf(5 * min), 30);
  assert.strictEqual(c.pointsOf(12 * min, 15), 25);
});

test('moitié prix au dernier quart d’heure, arrondie au supérieur', () => {
  assert.deepStrictEqual(['direction', 'hotZone', 'close'].map((t) => c.costOf(t, 0, cfg)), [15, 25, 40]);
  assert.deepStrictEqual(['direction', 'hotZone', 'close'].map((t) => c.costOf(t, 75 * min, cfg)), [8, 13, 20]);
});

test('refus : points, délai, indice inconnu', () => {
  const buy = (type, wallet, elapsedMs = 0) => c.refusal(type, { wallet, elapsedMs, nowMs: elapsedMs, cfg });
  assert.strictEqual(buy('direction'), null);
  assert.match(buy('hotZone'), /points/);
  assert.match(buy('toString'), /inconnu/);
  const wallet = { spent: 15, last: { direction: 10 * min } };
  assert.match(buy('direction', wallet, 12 * min), /disponible/);
  assert.strictEqual(buy('direction', wallet, 13 * min), null);
});

const from = { lat: 48, lng: 2 };
const moved = (dLat, dLng) => c.direction([{ ...from, atMs: 0 }, { lat: 48 + dLat, lng: 2 + dLng, atMs: 3 * min }], 3 * min);

test('direction en 8 secteurs, ou immobile', () => {
  assert.strictEqual(moved(0.002, 0), 'nord');
  assert.strictEqual(moved(-0.002, 0), 'sud');
  assert.strictEqual(moved(0, 0.003), 'est');
  assert.strictEqual(moved(0, -0.003), 'ouest');
  assert.strictEqual(moved(0.002, 0.003), 'nord-est');
  assert.strictEqual(moved(-0.002, -0.003), 'sud-ouest');
  assert.strictEqual(moved(0.0001, 0), 'immobile');
});

test('pas de direction sans recul suffisant', () => {
  assert.strictEqual(c.direction([], 0), null);
  assert.strictEqual(c.direction([{ ...from, atMs: 0 }, { ...from, atMs: 30000 }], 30000), null);
  assert.strictEqual(c.direction([{ ...from, atMs: 0 }, { ...from, atMs: 2 * min }], 20 * min), null);
});

test('l’historique garde 6 minutes, dans l’ordre', () => {
  let trail = [];
  for (const at of [0, 2, 1, 9, 9]) trail = c.addToTrail(trail, { ...from, atMs: at * min });
  assert.deepStrictEqual(trail.map((p) => p.atMs / min), [9]);
  trail = c.addToTrail(c.addToTrail([], { atMs: 2 * min }), { atMs: min });
  assert.deepStrictEqual(trail.map((p) => p.atMs / min), [1, 2]);
});

test('zone chaude : la moitié qui contient la position', () => {
  assert.strictEqual(c.halfOf({ lat: 48.001, lng: 2 }, from, true), 'nord');
  assert.strictEqual(c.halfOf({ lat: 47.999, lng: 2 }, from, true), 'sud');
  assert.strictEqual(c.halfOf({ lat: 48, lng: 2.001 }, from, false), 'est');
  assert.strictEqual(c.halfOf({ lat: 48, lng: 1.999 }, from, false), 'ouest');
});
