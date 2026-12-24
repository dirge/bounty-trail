'use strict';

// Bouton d'alerte (règles du jeu v0.6, section 11). Logique pure, sans Firebase.

// Android : canal à forte importance, créé par MainActivity.kt (même identifiant).
const CHANNEL_ID = 'alerte';

// L'alerte vaut pendant la partie, et reste possible pour les autres joueurs quand une
// première alerte vient de l'arrêter.
function canRaise(game) {
  if (!game) return false;
  if (game.status === 'running') return true;
  return game.status === 'over' && !!game.result && game.result.cause === 'distress';
}

// Ce que les autres joueurs liront. `position` : dernière position reçue, ou null.
function alertFor(name, position, nowMs) {
  return {
    name: name || '?',
    lat: position ? position.lat : null,
    lng: position ? position.lng : null,
    positionAtMs: position ? position.atMs : null,
    atMs: nowMs,
  };
}

// Jetons à prévenir : les joueurs encore dans la partie, sauf celui qui alerte.
// tokens et players : { uid: jeton } et [uid].
function recipients(tokens, players, senderUid) {
  return players.filter((uid) => uid !== senderUid && tokens[uid]).map((uid) => tokens[uid]);
}

// Notification (sans position : elle peut s'afficher sur un écran verrouillé).
function messageFor(name, code, tokens) {
  return {
    tokens,
    notification: {
      title: `Alerte : ${name || 'un joueur'} est en difficulté`,
      body: 'La partie est arrêtée. Ouvre Bounty Trail pour voir sa position.',
    },
    data: { code, type: 'distress' },
    android: {
      priority: 'high',
      ttl: 60 * 60 * 1000,
      notification: { channelId: CHANNEL_ID, sound: 'default' },
    },
  };
}

module.exports = { canRaise, alertFor, recipients, messageFor, CHANNEL_ID };
