'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { validateZone, MIN_RADIUS_M, MAX_RADIUS_M } = require('./zone');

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
