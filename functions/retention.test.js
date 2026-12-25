'use strict';
const test = require('node:test');
const assert = require('node:assert');
const r = require('./retention');

const running = { status: 'running' };
const over = (cause, extra) => ({ status: 'over', result: { cause }, ...extra });

test('effacement dès la fin, sauf après une alerte', () => {
  assert.strictEqual(r.purgeAtEnd(running, over('capture')), true);
  assert.strictEqual(r.purgeAtEnd(running, over('time')), true);
  assert.strictEqual(r.purgeAtEnd(running, over('distress')), false);
  assert.strictEqual(r.purgeAtEnd(over('time'), over('time', { purged: true })), false);
  assert.strictEqual(r.purgeAtEnd({ status: 'lobby' }, running), false);
  assert.strictEqual(r.purgeAtEnd(running, undefined), false);
});

const sweep = (game, nowMs) => r.sweepAction(game, { nowMs, huntEndsAtMs: 1000, endedAtMs: 1000 });

test('une partie abandonnée de tous est close après l’heure', () => {
  assert.strictEqual(sweep(running, 1000), null);
  assert.strictEqual(sweep(running, 1000 + r.CLOSE_MARGIN_MS), 'close');
});

test('après une alerte, les données restent 24 h', () => {
  assert.strictEqual(sweep(over('distress'), 1000 + r.ALERT_KEPT_MS - 1), null);
  assert.strictEqual(sweep(over('distress'), 1000 + r.ALERT_KEPT_MS), 'purge');
});

test('rattrapage des parties finies non effacées', () => {
  assert.strictEqual(sweep(over('time'), 2000), 'purge');
  assert.strictEqual(sweep(over('time', { purged: true }), 2000), null);
  assert.strictEqual(sweep({ status: 'lobby' }, 2000), null);
});
