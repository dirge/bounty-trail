'use strict';

// Effacement des données de partie (règles du jeu §11 : le partage de position ne dure que le
// temps de la partie). Logique pure, sans Firebase.
const ALERT_KEPT_MS = 24 * 60 * 60 * 1000; // après une alerte : le temps de porter secours
const CLOSE_MARGIN_MS = 5 * 60 * 1000;

const afterAlert = (game) => !!game.result && game.result.cause === 'distress';

// La partie vient de se terminer : faut-il effacer tout de suite ?
function purgeAtEnd(before, after) {
  return !!after && after.status === 'over' && (!before || before.status !== 'over') && !afterAlert(after);
}

// Contrôle régulier : 'close' (partie que personne n'a close), 'purge' ou null.
function sweepAction(game, { nowMs, huntEndsAtMs, endedAtMs }) {
  if (game.status === 'running') return nowMs >= huntEndsAtMs + CLOSE_MARGIN_MS ? 'close' : null;
  if (game.status !== 'over' || game.purged) return null;
  return afterAlert(game) && nowMs < endedAtMs + ALERT_KEPT_MS ? null : 'purge';
}

module.exports = { purgeAtEnd, sweepAction, ALERT_KEPT_MS, CLOSE_MARGIN_MS };
