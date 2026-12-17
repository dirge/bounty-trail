'use strict';
const test = require('node:test');
const assert = require('node:assert');
const { notReady } = require('./players');

test('seuls les joueurs au GPS confirmé sont prêts', () => {
  assert.deepEqual(notReady([{ name: 'Alice', gpsReady: true }]), []);
  assert.deepEqual(
    notReady([{ name: 'Alice', gpsReady: true }, { name: 'Bob', gpsReady: false }, { name: 'Zoé' }]),
    ['Bob', 'Zoé'],
  );
});
