'use strict';
const test = require('node:test');
const assert = require('node:assert');
const s = require('./schedule');

const MIN = 60 * 1000;
const T0 = 1_000_000_000_000;

test('pas d\'avance du fugitif : la chasse commence au lancement', () => {
  const st = s.state(T0, T0 + 5 * MIN);
  assert.equal(st.phase, 'hunt');
  assert.equal(st.current, null);
  assert.equal(st.nextRevealAt, T0 + 10 * MIN);
  assert.equal(s.state(T0, T0 + 10_000).current.index, 0);
});

test('apparition de 15 s puis disparition', () => {
  const during = s.state(T0, T0 + 10 * MIN + 10_000);
  assert.equal(during.current.index, 1);
  assert.equal(during.current.diameterM, 300);
  const after = s.state(T0, T0 + 10 * MIN + 15_000);
  assert.equal(after.current, null);
  assert.equal(after.nextRevealAt, T0 + 20 * MIN);
});

test('cercle qui se resserre et cadence de 3 min au dernier quart d\'heure', () => {
  assert.equal(s.diameterAt(50 * MIN), 200);
  assert.equal(s.diameterAt(80 * MIN), 100);
  const offs = s.revealOffsets().map((o) => o / MIN);
  assert.deepEqual(offs, [0, 10, 20, 30, 40, 50, 60, 70, 75, 78, 81, 84, 87]);
});

test('fin de partie', () => {
  for (const min of [5, 50, 89]) assert.equal(s.state(T0, T0 + min * MIN).huntEndsAt, T0 + 90 * MIN);
  assert.equal(s.state(T0, T0 + 90 * MIN).phase, 'over');
});

test('le cercle contient la position du fugitif', () => {
  for (let i = 0; i < 200; i++) {
    const c = s.makeCircle(48.85, 2.35, 300);
    const dLat = (c.lat - 48.85) * 111320;
    const dLng = (c.lng - 2.35) * 111320 * Math.cos((48.85 * Math.PI) / 180);
    const d = Math.hypot(dLat, dLng);
    assert.ok(d <= c.radiusM * 0.71);
    assert.ok(d < c.radiusM);
  }
});

test('durée et intervalle paramétrables', () => {
  const cfg = s.configOf({ huntMin: 60, revealEveryMin: 15 });
  assert.deepEqual(s.revealOffsets(cfg).map((o) => o / MIN), [0, 15, 30, 45, 48, 51, 54, 57]);
  assert.equal(s.diameterAt(10 * MIN, cfg), 300);
  assert.equal(s.diameterAt(30 * MIN, cfg), 200);
  assert.equal(s.diameterAt(45 * MIN, cfg), 100);
  assert.equal(s.state(T0, T0 + 60 * MIN - 1, cfg).phase, 'hunt');
  assert.equal(s.state(T0, T0 + 60 * MIN, cfg).phase, 'over');
  assert.equal(s.state(T0, T0 + 40 * MIN, cfg).nextRevealAt, T0 + 45 * MIN);
});

test('chasse courte : le dernier quart d\'heure est plafonné au tiers de la durée', () => {
  const cfg = s.configOf({ huntMin: 30, revealEveryMin: 10 });
  assert.equal(cfg.lastQuarterMs, 10 * MIN);
  assert.deepEqual(s.revealOffsets(cfg).map((o) => o / MIN), [0, 10, 20, 23, 26, 29]);
  assert.equal(s.diameterAt(19 * MIN, cfg), 200);
  assert.equal(s.diameterAt(20 * MIN, cfg), 100);
});

test('valeurs par défaut pour une ancienne partie sans paramètres', () => {
  assert.deepEqual(s.revealOffsets(s.configOf({})), s.revealOffsets());
  assert.equal(s.configOf({}).huntMs, 90 * MIN);
});

test('diamètres, cadence finale et durée d\'apparition paramétrables', () => {
  const cfg = s.configOf({ lastRevealEveryMin: 5, revealSec: 40, diameter1M: 500, diameter2M: 400, diameter3M: 60 });
  assert.equal(s.diameterAt(0, cfg), 500);
  assert.equal(s.diameterAt(45 * MIN, cfg), 400);
  assert.equal(s.diameterAt(75 * MIN, cfg), 60);
  assert.deepEqual(s.revealOffsets(cfg).map((o) => o / MIN).slice(-3), [75, 80, 85]);
  assert.equal(s.state(T0, T0 + 39_999, cfg).current.endsAt, T0 + 40_000);
  assert.equal(s.state(T0, T0 + 40_000, cfg).current, null);
});

test('validation des bornes et des entiers', () => {
  assert.equal(s.validateConfig(s.DEFAULTS), null);
  for (const [key, [lo, hi]] of Object.entries(s.BOUNDS)) {
    for (const ok of [lo, hi]) assert.equal(s.validateConfig({ ...s.DEFAULTS, [key]: ok }), null);
    for (const bad of [lo - 1, hi + 1, lo + 0.5, String(lo), null, NaN]) {
      assert.notEqual(s.validateConfig({ ...s.DEFAULTS, [key]: bad }), null, `${key} = ${bad}`);
    }
  }
  assert.throws(() => s.configOf({ huntMin: 5 }));
});
