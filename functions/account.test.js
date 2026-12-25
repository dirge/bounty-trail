'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { blocks, cleanGame } = require('./account');

const REMOVE = Symbol('remove');
const clean = (game) => cleanGame(game, 'me', REMOVE);

test('seule une chasse en cours, où je joue, bloque la suppression', () => {
  const at = (status, nowMs, isPlayer = true) => blocks({ status }, { isPlayer, nowMs, huntEndsAtMs: 100 });
  assert.strictEqual(at('running', 50), true);
  assert.strictEqual(at('running', 100), false);
  assert.strictEqual(at('running', 50, false), false);
  assert.strictEqual(at('lobby', 50), false);
  assert.strictEqual(at('over', 50), false);
});

test('ma salle d’attente est supprimée', () => {
  assert.deepStrictEqual(clean({ status: 'lobby', hostUid: 'me' }), { remove: true });
});

test('dans la salle d’un autre, je ne reste pas fugitif', () => {
  assert.deepStrictEqual(clean({ status: 'lobby', hostUid: 'a', fugitiveUid: 'me' }), { patch: { fugitiveUid: null } });
});

test('une partie finie ne me désigne plus', () => {
  const { patch } = clean({
    status: 'over',
    hostUid: 'me',
    fugitiveUid: 'a',
    capture: { hunterUid: 'me', hunterName: 'Moi' },
    result: { capturerUid: 'me' },
    captureLock: { me: 1 },
  });
  assert.deepStrictEqual(patch, {
    hostUid: 'deleted',
    'capture.hunterUid': 'deleted',
    'capture.hunterName': 'Compte supprimé',
    'result.capturerUid': null,
    'captureLock.me': REMOVE,
  });
});

test('une partie sans moi n’est pas touchée', () => {
  assert.deepStrictEqual(clean({ status: 'over', hostUid: 'a', fugitiveUid: 'b' }), { patch: {} });
});
