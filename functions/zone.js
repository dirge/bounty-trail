'use strict';

// Zone de jeu (règles du jeu v0.6, section 10) : un cercle défini par l'organisateur avant la
// partie. Logique pure, sans Firebase.
// Bornes identiques à firestore.rules et à zoneRadiusRange dans lib/services/game_service.dart.
const MIN_RADIUS_M = 250;
const MAX_RADIUS_M = 1500;

const within = (v, min, max) => typeof v === 'number' && v >= min && v <= max;

// null si la zone est utilisable, sinon le message à afficher.
function validateZone(zone) {
  if (!zone) return 'Définis la zone de jeu.';
  if (!within(zone.lat, -90, 90) || !within(zone.lng, -180, 180) || !within(zone.radiusM, MIN_RADIUS_M, MAX_RADIUS_M)) {
    return 'Zone de jeu invalide, définis-la à nouveau.';
  }
  return null;
}

module.exports = { validateZone, MIN_RADIUS_M, MAX_RADIUS_M };
