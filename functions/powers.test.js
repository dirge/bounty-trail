'use strict';
const test = require('node:test');
const assert = require('node:assert');
const p = require('./powers');
const { distanceM } = require('./zone');

const min = 60 * 1000;
const T = 1000000000;
const jam = (state, atMin, nextIndex = 2) => p.jamRefusal(state, { startedAtMs: T, nowMs: T + atMin * min, nextIndex });

test('3 leurres, un seul posé à la fois', () => {
  assert.strictEqual(p.decoyRefusal({}), null);
  assert.match(p.decoyRefusal({ decoys: 1, armed: true }), /attend/);
  assert.strictEqual(p.decoyRefusal({ decoys: 2, armed: false }), null);
  assert.match(p.decoyRefusal({ decoys: 3 }), /Plus/);
});

test('2 brouillages, un par tranche de 30 minutes', () => {
  assert.strictEqual(jam({}, 0), null);
  const one = { jams: [{ atMs: T + 29 * min, index: 3 }] };
  assert.match(jam(one, 29.5, 4), /30 minutes/);
  assert.strictEqual(jam(one, 30, 4), null);
  assert.match(jam({ jams: [...one.jams, { atMs: T + 31 * min, index: 4 }] }, 65, 7), /Plus/);
  assert.strictEqual(p.summary(one, { startedAtMs: T, nowMs: T + 29.5 * min }).jamReadyAt, T + 30 * min);
});

test('brouillage refusé si l’apparition visée l’est déjà ou n’existe pas', () => {
  assert.match(jam({ jams: [{ atMs: T, index: 3 }] }, 31, 3), /déjà/);
  assert.match(jam({}, 89, null), /plus/);
});

test('la fausse direction n’est jamais la vraie', () => {
  for (const r of [0, 0.5, 0.99]) {
    assert.ok(['sud-est', 'sud', 'sud-ouest'].includes(p.falseDirection('nord', () => r)));
    assert.notStrictEqual(p.falseDirection('ouest', () => r), 'ouest');
    assert.ok(p.falseDirection('immobile', () => r));
  }
  assert.strictEqual(p.falseHalf('nord'), 'sud');
  assert.strictEqual(p.falseHalf('ouest'), 'est');
});

test('faux endroit à 100 à 200 m', () => {
  const real = { lat: 48, lng: 2 };
  for (const r of [0, 0.3, 0.999]) {
    const d = distanceM(real, p.falsePosition(real, () => r));
    assert.ok(d > 99 && d < 201, String(d));
  }
});
