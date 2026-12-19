import 'package:bounty_trail/game_result.dart';
import 'package:bounty_trail/services/game_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const causes = ['time', 'capture', 'abandon', 'forbidden-zone', 'out-of-zone', 'signal-fault', 'signal-breakdown'];

  GameResult make(String cause, String winner, String prize, {String? capturer}) =>
      GameResult(cause: cause, winner: winner, prize: prize, capturerUid: capturer);

  test('la réponse du serveur est lue, avec le chasseur qui a capturé', () {
    final r = Reveal.fromMap({
      'phase': 'over',
      'result': {'cause': 'capture', 'winner': 'hunters', 'prize': 'capturer', 'capturerUid': 'u1', 'endedAt': 5},
    });
    expect(r.result!.cause, 'capture');
    expect(r.result!.capturerUid, 'u1');
    expect(Reveal.fromMap({'phase': 'over'}).result, isNull); // serveur pas à jour
    expect(Reveal.fromMap({'phase': 'hunt'}).result, isNull);
  });

  test('victoire, défaite ou partie annulée selon le camp', () {
    final time = make('time', 'fugitive', 'fugitive');
    expect(time.verdict(isFugitive: true), 'Victoire');
    expect(time.verdict(isFugitive: false), 'Défaite');
    final abandon = make('abandon', 'hunters', 'hunters');
    expect(abandon.verdict(isFugitive: true), 'Défaite');
    expect(abandon.verdict(isFugitive: false), 'Victoire');
    final breakdown = make('signal-breakdown', 'none', 'none');
    expect(breakdown.cancelled, isTrue);
    expect(breakdown.verdict(isFugitive: true), 'Partie annulée');
    expect(breakdown.verdict(isFugitive: false), 'Partie annulée');
  });

  test('capture : seul le chasseur qui a capturé empoche la prime', () {
    final r = make('capture', 'hunters', 'capturer', capturer: 'u1');
    expect(r.message(isFugitive: false, myUid: 'u1'), contains('la prime est pour toi'));
    expect(r.message(isFugitive: false, myUid: 'u2'), contains('Un autre chasseur'));
    expect(r.message(isFugitive: true, myUid: 'u3'), contains('Tu perds la prime'));
  });

  test('faute ou abandon : parts égales ; panne : personne ne touche la prime', () {
    for (final c in ['abandon', 'forbidden-zone', 'out-of-zone', 'signal-fault']) {
      final r = make(c, 'hunters', 'hunters');
      expect(r.message(isFugitive: true), contains('parts égales'), reason: c);
      expect(r.message(isFugitive: false), contains('parts égales'), reason: c);
    }
    final panne = make('signal-breakdown', 'none', 'none');
    expect(panne.message(isFugitive: false), contains('personne ne touche la prime'));
  });

  test('chaque cause a un titre et un message propres, et une cause inconnue reste lisible', () {
    final titles = {for (final c in causes) make(c, 'none', 'none').headline};
    expect(titles.length, causes.length - 1); // « Fugitif exclu » sert aux deux causes de zone
    final unknown = make('autre', 'none', 'none');
    expect(unknown.headline, 'Partie terminée');
    expect(unknown.message(isFugitive: true), isNotEmpty);
  });
}
