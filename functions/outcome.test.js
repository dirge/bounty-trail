'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { outcomeFor, CAUSES } = require('./outcome');

test('temps écoulé : le fugitif garde la prime', () => {
  assert.deepEqual(outcomeFor('time'), { cause: 'time', winner: 'fugitive', prize: 'fugitive' });
});

test('capture : tout pour le chasseur qui capture', () => {
  assert.deepEqual(outcomeFor('capture', { capturerUid: 'u1' }), {
    cause: 'capture', winner: 'hunters', prize: 'capturer', capturerUid: 'u1',
  });
  assert.throws(() => outcomeFor('capture'));
  assert.throws(() => outcomeFor('capture', { capturerUid: '' }));
});

test('faute ou abandon du fugitif : les chasseurs se partagent la prime', () => {
  for (const cause of ['abandon', 'forbidden-zone', 'out-of-zone', 'signal-fault']) {
    assert.deepEqual(outcomeFor(cause), { cause, winner: 'hunters', prize: 'hunters' });
  }
});

test('panne : partie annulée, personne ne gagne', () => {
  assert.deepEqual(outcomeFor('signal-breakdown'), { cause: 'signal-breakdown', winner: 'none', prize: 'none' });
});

test('cause inconnue refusée (y compris les noms hérités de Object)', () => {
  assert.throws(() => outcomeFor('nimporte'));
  assert.throws(() => outcomeFor('constructor'));
  assert.throws(() => outcomeFor(undefined));
});

test('seul un camp ou personne gagne, et la prime suit le vainqueur', () => {
  for (const [cause, r] of Object.entries(CAUSES)) {
    assert.ok(['fugitive', 'hunters', 'none'].includes(r.winner), cause);
    assert.equal(r.winner === 'none', r.prize === 'none', cause);
    if (r.winner === 'fugitive') assert.equal(r.prize, 'fugitive', cause);
    if (r.winner === 'hunters') assert.ok(['capturer', 'hunters'].includes(r.prize), cause);
  }
});
