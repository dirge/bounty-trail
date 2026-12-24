'use strict';

// Issue d'une partie (règles du jeu v0.5, section 9).
//   winner : camp vainqueur ('fugitive' | 'hunters' | 'none' = partie annulée)
//   prize  : qui touche la prime ('fugitive' | 'capturer' | 'hunters' = parts égales | 'none')
// La cause est enregistrée telle quelle : l'appli en tire le message à afficher.
const CAUSES = {
  distress: { winner: 'none', prize: 'none' }, // bouton d'alerte : partie interrompue (§11)
  time: { winner: 'fugitive', prize: 'fugitive' }, // temps écoulé sans capture
  capture: { winner: 'hunters', prize: 'capturer' }, // le chasseur qui capture empoche tout
  abandon: { winner: 'hunters', prize: 'hunters' }, // le fugitif abandonne
  'forbidden-zone': { winner: 'hunters', prize: 'hunters' }, // plus de 30 s en zone interdite
  'out-of-zone': { winner: 'hunters', prize: 'hunters' }, // 5 min cumulées hors zone
  'signal-fault': { winner: 'hunters', prize: 'hunters' }, // signal perdu 5 min, par faute
  'signal-breakdown': { winner: 'none', prize: 'none' }, // signal perdu 5 min, par panne : annulée
};

// -> { cause, winner, prize, capturerUid? }. Lève une erreur pour une cause inconnue
// ou une capture sans chasseur : un résultat incomplet ne doit jamais être enregistré.
function outcomeFor(cause, { capturerUid } = {}) {
  const rule = Object.hasOwn(CAUSES, cause) ? CAUSES[cause] : null;
  if (!rule) throw new Error(`Cause de fin de partie inconnue : ${cause}`);
  if (cause === 'capture') {
    if (typeof capturerUid !== 'string' || !capturerUid) throw new Error('Une capture doit nommer le chasseur.');
    return { cause, ...rule, capturerUid };
  }
  return { cause, ...rule };
}

module.exports = { outcomeFor, CAUSES };
