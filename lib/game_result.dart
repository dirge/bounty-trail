/// Issue d'une partie, telle que l'enregistre le serveur (functions/outcome.js,
/// règles v0.5 §9). Le serveur donne la cause ; les messages sont écrits ici.
class GameResult {
  const GameResult({required this.cause, required this.winner, required this.prize, this.capturerUid, this.prizePct = 100});

  /// time | capture | abandon | forbidden-zone | out-of-zone | signal-fault | signal-breakdown | distress
  final String cause;
  final String winner; // fugitive | hunters | none (partie annulée)
  final String prize; // fugitive | capturer | hunters (parts égales) | none
  final String? capturerUid;
  final int prizePct; // ce qui reste de la prime après les pénalités

  /// Serveur pas encore à jour : seule la fin du temps existait, le fugitif gagne.
  static const timeUp = GameResult(cause: 'time', winner: 'fugitive', prize: 'fugitive');

  factory GameResult.fromMap(Map<Object?, Object?> m) => GameResult(
        cause: m['cause'] as String,
        winner: m['winner'] as String,
        prize: m['prize'] as String,
        capturerUid: m['capturerUid'] as String?,
        prizePct: (m['prizePct'] as num?)?.toInt() ?? 100,
      );

  bool get cancelled => winner == 'none';

  /// Vrai si le camp du joueur a gagné.
  bool won({required bool isFugitive}) => winner == (isFugitive ? 'fugitive' : 'hunters');

  /// « Victoire », « Défaite » ou « Partie annulée », du point de vue du joueur.
  String verdict({required bool isFugitive}) =>
      cancelled ? 'Partie annulée' : won(isFugitive: isFugitive) ? 'Victoire' : 'Défaite';

  /// Grand titre : ce qui a mis fin à la partie.
  String get headline => switch (cause) {
        'distress' => 'Alerte',
        'time' => 'Temps écoulé',
        'capture' => 'Capturé',
        'abandon' => 'Abandon',
        'forbidden-zone' || 'out-of-zone' => 'Fugitif exclu',
        'signal-fault' => 'Signal perdu',
        'signal-breakdown' => 'Panne',
        _ => 'Partie terminée',
      };

  /// Explication et sort de la prime. [myUid] sert à reconnaître le chasseur qui a capturé.
  String message({required bool isFugitive, String? myUid}) {
    final mine = capturerUid != null && capturerUid == myUid;
    switch (cause) {
      case 'distress':
        return 'Un joueur a déclenché l’alerte. La partie est annulée.';
      case 'time':
        final share = prizePct < 100 ? 'la prime restante' : 'toute la prime';
        return isFugitive
            ? "Personne ne t'a capturé : tu gardes $share."
            : "Personne n'a capturé le fugitif : il garde $share.";
      case 'capture':
        if (isFugitive) return "Un chasseur t'a capturé. Tu perds la prime.";
        return mine
            ? 'Tu as capturé le fugitif : la prime est pour toi.'
            : 'Un autre chasseur a capturé le fugitif et empoche la prime.';
      case 'abandon':
        return isFugitive
            ? 'Tu as abandonné. Les chasseurs se partagent la prime restante à parts égales.'
            : 'Le fugitif a abandonné. Vous vous partagez la prime restante à parts égales.';
      case 'forbidden-zone':
        return isFugitive
            ? 'Tu es resté plus de 30 secondes en zone interdite. Les chasseurs se partagent la prime restante à parts égales.'
            : 'Le fugitif est resté plus de 30 secondes en zone interdite. Vous vous partagez la prime restante à parts égales.';
      case 'out-of-zone':
        return isFugitive
            ? 'Tu as passé 5 minutes hors de la zone de jeu. Les chasseurs se partagent la prime restante à parts égales.'
            : 'Le fugitif a passé 5 minutes hors de la zone de jeu. Vous vous partagez la prime restante à parts égales.';
      case 'signal-fault':
        return isFugitive
            ? 'Ton signal est resté perdu 5 minutes. Les chasseurs se partagent la prime restante à parts égales.'
            : 'Le signal du fugitif est resté perdu 5 minutes. Vous vous partagez la prime restante à parts égales.';
      case 'signal-breakdown':
        return isFugitive
            ? 'Ton téléphone a perdu le signal 5 minutes (batterie vide ?). La partie est annulée : personne ne touche la prime.'
            : 'Le téléphone du fugitif est tombé en panne (batterie vide ?). La partie est annulée : personne ne touche la prime.';
      default:
        return 'La partie est terminée.';
    }
  }
}
