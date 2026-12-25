'use strict';

// Suppression d'un compte : que faire de chaque partie où il apparaît. Logique pure.
const GONE = 'deleted';

// Partie en cours dont la chasse n'est pas finie : on ne la casse pas sous les pieds des autres.
// (Une partie que personne n'a close reste « running » : passé l'heure, elle ne bloque plus.)
function blocks(game, { isPlayer, nowMs, huntEndsAtMs }) {
  return isPlayer && game.status === 'running' && nowMs < huntEndsAtMs;
}

// -> { remove: true } (salle d'attente du joueur) ou { patch } : ce qui le désigne dans la
// partie est effacé. `removeField` : sentinelle Firestore de suppression d'un champ.
function cleanGame(game, uid, removeField) {
  if (game.status === 'lobby' && game.hostUid === uid) return { remove: true };
  const patch = {};
  if (game.hostUid === uid) patch.hostUid = GONE;
  if (game.fugitiveUid === uid) patch.fugitiveUid = game.status === 'lobby' ? null : GONE;
  if (game.capture && game.capture.hunterUid === uid) {
    patch['capture.hunterUid'] = GONE;
    patch['capture.hunterName'] = 'Compte supprimé';
  }
  if (game.result && game.result.capturerUid === uid) patch['result.capturerUid'] = null;
  if (game.captureLock && uid in game.captureLock) patch[`captureLock.${uid}`] = removeField;
  return { patch };
}

module.exports = { blocks, cleanGame, GONE };
