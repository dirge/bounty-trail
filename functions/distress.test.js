'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { canRaise, alertFor, recipients, messageFor } = require('./distress');

test("l'alerte vaut pendant la partie et après une première alerte", () => {
  assert.equal(canRaise({ status: 'running' }), true);
  assert.equal(canRaise({ status: 'over', result: { cause: 'distress' } }), true);
  assert.equal(canRaise({ status: 'over', result: { cause: 'capture' } }), false);
  assert.equal(canRaise({ status: 'lobby' }), false);
  assert.equal(canRaise(undefined), false);
});

test('alerte avec ou sans position connue', () => {
  assert.deepEqual(alertFor('Ana', { lat: 1, lng: 2, atMs: 3 }, 4), { name: 'Ana', lat: 1, lng: 2, positionAtMs: 3, atMs: 4 });
  assert.deepEqual(alertFor(undefined, null, 4), { name: '?', lat: null, lng: null, positionAtMs: null, atMs: 4 });
});

test("on prévient les joueurs présents, pas l'expéditeur", () => {
  const tokens = { a: 'ta', b: 'tb', parti: 'tp' };
  assert.deepEqual(recipients(tokens, ['a', 'b', 'sans-jeton'], 'a'), ['tb']);
});

test('la notification ne contient aucune position', () => {
  const m = messageFor('Ana', 'ABCD', ['t']);
  assert.match(m.notification.title, /Ana/);
  assert.deepEqual(m.data, { code: 'ABCD', type: 'distress' });
  assert.equal(m.android.priority, 'high');
});
