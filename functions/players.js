'use strict';

// Noms des joueurs dont le téléphone n'a pas confirmé que sa localisation est active.
// Une fiche sans `gpsReady` (ancienne version de l'appli) compte comme non prête.
function notReady(players) {
  return players.filter((p) => p.gpsReady !== true).map((p) => p.name || '?');
}

module.exports = { notReady };
