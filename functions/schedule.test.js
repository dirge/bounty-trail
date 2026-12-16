'use strict';
const test = require('node:test');
const assert = require('node:assert');
const s = require('./schedule');

const MIN = 60 * 1000;
const T0 = 1_000_000_000_000;

test('pas de cercle pendant l\'avance du fugitif, prochaine apparition à la fin', () => {
  const st = s.state(T0, T0 + 5 * MIN);
  assert.equal(st.phase, 'headstart');
  assert.equal(st.current, null);
  assert.equal(st.nextRevealAt, T0 + 10 * MIN);
});

test('apparition de 30 s puis disparition', () => {
  const during = s.state(T0, T0 + 10 * MIN + 10_000);
  assert.equal(during.current.index, 0);
  assert.equal(during.current.diameterM, 300);
  const after = s.state(T0, T0 + 10 * MIN + 30_000);
  assert.equal(after.current, null);
  assert.equal(after.nextRevealAt, T0 + 20 * MIN);
});

test('cercle qui se resserre et cadence de 5 min au dernier quart d\'heure', () => {
  assert.equal(s.diameterAt(50 * MIN), 250);
  assert.equal(s.diameterAt(80 * MIN), 150);
  const offs = s.revealOffsets().map((o) => o / MIN);
  assert.deepEqual(offs, [0, 10, 20, 30, 40, 50, 60, 70, 75, 80, 85]);
});

test('fin de partie', () => {
  assert.equal(s.state(T0, T0 + 100 * MIN).phase, 'over');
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
