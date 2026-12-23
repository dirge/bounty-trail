'use strict';

// Abandon du fugitif (règles du jeu v0.6, section 9).

// Que devient la partie quand le fugitif abandonne ? `capture` : demande enregistrée ou null.
// -> 'capture' | 'time' | 'abandon'
// Une demande de capture en attente est comptée : abandonner ne sert pas à l'esquiver.
// Une chasse déjà terminée le reste : abandonner trop tard ne fait pas perdre le fugitif.
function atAbandon(capture, huntOver) {
  if (capture && capture.state === 'pending') return 'capture';
  return huntOver ? 'time' : 'abandon';
}

module.exports = { atAbandon };
