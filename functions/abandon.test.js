'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { atAbandon } = require('./abandon');

test('abandon en pleine chasse', () => {
  assert.equal(atAbandon(undefined, false), 'abandon');
  assert.equal(atAbandon({ state: 'declined' }, false), 'abandon');
});

test('une demande de capture en attente est comptée', () => {
  assert.equal(atAbandon({ state: 'pending' }, false), 'capture');
  assert.equal(atAbandon({ state: 'pending' }, true), 'capture');
});

test('chasse déjà terminée : le temps fait foi', () => {
  assert.equal(atAbandon(null, true), 'time');
});
