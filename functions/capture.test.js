'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { distanceM, checkRequest, atTimeUp, CAPTURE_RADIUS_M } = require('./capture');

const NOW = 1_000_000;
const here = { lat: 48.8566, lng: 2.3522, atMs: NOW - 5000 };
// ~1 m de latitude = 1 / 111 320 degré.
const metresNorth = (m) => ({ ...here, lat: here.lat + m / 111320 });
const base = { hunterPos: here, fugitivePos: metresNorth(5), nowMs: NOW, pending: false, lockUntilMs: 0 };

test('distance : 0 sur place, ~111 km par degré de latitude', () => {
  assert.equal(distanceM(here, here), 0);
  assert.ok(Math.abs(distanceM({ lat: 0, lng: 0 }, { lat: 1, lng: 0 }) - 111195) < 100);
});

test('à portée : la demande est recevable', () => {
  assert.deepEqual(checkRequest(base), { ok: true });
  assert.equal(checkRequest({ ...base, fugitivePos: metresNorth(CAPTURE_RADIUS_M - 1) }).ok, true);
});

test('trop loin : refusée, et la tentative compte dans le délai, sans donner la distance', () => {
  const r = checkRequest({ ...base, fugitivePos: metresNorth(CAPTURE_RADIUS_M + 2) });
  assert.equal(r.ok, false);
  assert.equal(r.reason, 'too-far');
  assert.equal(r.lock, true);
  assert.doesNotMatch(r.message, /\d+ m\b(?!\))/); // pas de « 42 m » : seul le seuil de 15 m est cité
});

test('position absente ou trop ancienne : refusée sans pénalité', () => {
  for (const [key, reason] of [['hunterPos', 'hunter-position'], ['fugitivePos', 'fugitive-position']]) {
    for (const pos of [null, { ...here, atMs: NOW - 61_000 }]) {
      const r = checkRequest({ ...base, [key]: pos });
      assert.deepEqual([r.ok, r.reason, r.lock], [false, reason, false]);
    }
  }
});

test('demande déjà en cours, ou chasseur en attente', () => {
  assert.equal(checkRequest({ ...base, pending: true }).reason, 'pending');
  const r = checkRequest({ ...base, lockUntilMs: NOW + 12_300 });
  assert.equal(r.reason, 'wait');
  assert.match(r.message, /13 s/);
  assert.equal(checkRequest({ ...base, lockUntilMs: NOW }).ok, true); // délai écoulé
});

test('temps écoulé : une capture demandée à temps garde son délai de réponse', () => {
  const pending = { state: 'pending', expiresAtMs: NOW + 4000 };
  assert.equal(atTimeUp(pending, NOW), 'wait');
  assert.equal(atTimeUp(pending, NOW + 4000), 'capture'); // restée sans réponse
  assert.equal(atTimeUp({ ...pending, state: 'declined' }, NOW), 'time');
  assert.equal(atTimeUp(null, NOW), 'time');
});
