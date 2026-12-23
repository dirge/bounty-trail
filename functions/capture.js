'use strict';

// Capture du fugitif (règles du jeu v0.6, section 8).
// Un chasseur à moins de 15 m (d'après le GPS) demande la capture ; le fugitif confirme
// dans les 10 secondes. Sans réponse, la capture est validée d'office (il ne peut pas
// refuser de se laisser capturer) ; il peut seulement la contester (GPS imprécis).
const CAPTURE_RADIUS_M = 15;
const CONFIRM_WINDOW_MS = 10 * 1000;
// Après chaque demande, et après chaque tentative hors de portée, le chasseur patiente :
// sinon des essais répétés serviraient à sonder la présence du fugitif autour de lui.
const RETRY_DELAY_MS = 30 * 1000;
// L'appli renvoie une position toutes les 30 s : au-delà, elle n'est plus fiable pour mesurer 15 m.
const POSITION_MAX_AGE_MS = 60 * 1000;

const EARTH_RADIUS_M = 6371000;

// Distance en mètres entre deux points {lat, lng} (haversine).
function distanceM(a, b) {
  const rad = (d) => (d * Math.PI) / 180;
  const dLat = rad(b.lat - a.lat);
  const dLng = rad(b.lng - a.lng);
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_M * Math.asin(Math.min(1, Math.sqrt(h)));
}

// Une demande est-elle recevable ? Positions : { lat, lng, atMs } ou null si inconnue.
// -> { ok: true } | { ok: false, reason, message, lock }. `lock` : la tentative compte
// dans le délai d'attente du chasseur. Le message ne donne jamais la distance au fugitif.
function checkRequest({ hunterPos, fugitivePos, nowMs, pending, lockUntilMs }) {
  if (pending) return { ok: false, reason: 'pending', message: 'Une demande de capture est déjà en cours.', lock: false };
  if (lockUntilMs && lockUntilMs > nowMs) {
    const s = Math.ceil((lockUntilMs - nowMs) / 1000);
    return { ok: false, reason: 'wait', message: `Patiente encore ${s} s avant de retenter.`, lock: false };
  }
  const fresh = (p) => p && nowMs - p.atMs <= POSITION_MAX_AGE_MS;
  if (!fresh(hunterPos)) {
    return { ok: false, reason: 'hunter-position', message: "Ta position n'est pas à jour : vérifie ton GPS.", lock: false };
  }
  if (!fresh(fugitivePos)) {
    return { ok: false, reason: 'fugitive-position', message: "La position du fugitif n'est pas à jour : capture impossible pour l'instant.", lock: false };
  }
  if (distanceM(hunterPos, fugitivePos) > CAPTURE_RADIUS_M) {
    return { ok: false, reason: 'too-far', message: `Le fugitif n'est pas à portée (${CAPTURE_RADIUS_M} m). Réessaie dans ${RETRY_DELAY_MS / 1000} s.`, lock: true };
  }
  return { ok: true };
}

// Temps de chasse écoulé : que devient la partie ? `capture` : la demande enregistrée,
// { state, expiresAtMs }, ou null. Une demande faite à temps garde ses 10 s de réponse.
// -> 'wait' (réponse encore attendue) | 'capture' (restée sans réponse) | 'time'.
function atTimeUp(capture, nowMs) {
  if (!capture || capture.state !== 'pending') return 'time';
  return capture.expiresAtMs > nowMs ? 'wait' : 'capture';
}

module.exports = { CAPTURE_RADIUS_M, CONFIRM_WINDOW_MS, RETRY_DELAY_MS, POSITION_MAX_AGE_MS, distanceM, checkRequest, atTimeUp };
