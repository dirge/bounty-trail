'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { status, causeFor } = require('./signal');

const s = 1000;
const min = 60 * s;
const T = 1000000000;
const at = (elapsedMs, extra = {}) => status({ lastAtMs: T, nowMs: T + elapsedMs, huntEndsAtMs: T + 90 * min, ...extra });

test('signal perdu au-delà de 90 s seulement', () => {
  assert.strictEqual(at(90 * s).currentMs, 0);
  assert.strictEqual(at(91 * s).currentMs, 91 * s);
});

test('2 minutes tolérées, puis -10 % par minute', () => {
  assert.strictEqual(at(2 * min).prizePct, 100);
  assert.strictEqual(at(3 * min).prizePct, 90);
  assert.strictEqual(at(4 * min + 30 * s).prizePct, 75);
});

test('disqualifié à 5 minutes, sans que la pénalité continue ensuite', () => {
  assert.strictEqual(at(5 * min - s).disqualifiedAtMs, null);
  const r = at(20 * min);
  assert.strictEqual(r.disqualifiedAtMs, T + 5 * min);
  assert.strictEqual(r.prizePct, 70);
});

test('tolérance à chaque coupure, 5 minutes cumulées', () => {
  const gaps = { 1: 110 * s, 2: 110 * s };
  assert.strictEqual(at(0, { gaps }).prizePct, 100);
  assert.strictEqual(at(0, { gaps }).totalMs, 220 * s);
  // Il reste 80 s, mais la coupure n'est déclarée qu'à 90 s.
  assert.strictEqual(at(89 * s, { gaps }).disqualifiedAtMs, null);
  assert.strictEqual(at(91 * s, { gaps }).disqualifiedAtMs, T + 90 * s);
});

test('une coupure déjà enregistrée ne compte pas deux fois', () => {
  assert.strictEqual(at(3 * min, { gaps: { [T]: 3 * min } }).totalMs, 3 * min);
});

test('la fin de la chasse arrête le décompte', () => {
  const r = at(20 * min, { huntEndsAtMs: T + 3 * min });
  assert.strictEqual(r.currentMs, 3 * min);
  assert.strictEqual(r.disqualifiedAtMs, null);
  assert.strictEqual(r.prizePct, 90);
});

test('panne sous 5 % de batterie, faute sinon', () => {
  assert.strictEqual(causeFor(4), 'signal-breakdown');
  assert.strictEqual(causeFor(5), 'signal-fault');
  assert.strictEqual(causeFor(undefined), 'signal-fault');
});
