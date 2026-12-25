'use strict';

// Prime restante (règles du jeu v0.6, section 9) : -10 % par minute pénalisée. Les pénalités
// simultanées (hors zone et signal perdu) ne se cumulent pas : on compte la réunion des périodes.
const PRIZE_PCT_PER_MIN = 10;

// periods : [[deMs, àMs]] ; rien n'est compté après untilMs (fin de la partie).
function prizePct(periods, untilMs = Infinity) {
  let total = 0;
  let covered = -Infinity;
  for (const [from, to] of [...periods].sort((a, b) => a[0] - b[0])) {
    const end = Math.min(to, untilMs);
    const start = Math.max(from, covered);
    if (end > start) total += end - start;
    covered = Math.max(covered, end);
  }
  return Math.max(0, Math.round(100 - (total * PRIZE_PCT_PER_MIN) / 60000));
}

module.exports = { prizePct };
