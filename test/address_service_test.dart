import 'package:bounty_trail/services/address_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('lit les résultats, identifie l’appli et ne redemande pas la même adresse', () async {
    final requests = <http.Request>[];
    final service = AddressService(client: MockClient((r) async {
      requests.add(r);
      return http.Response('[{"display_name":"Place de la Mairie","lat":"48.1","lon":"-1.6"}]', 200);
    }));
    final found = await service.search(' place de la mairie ');
    expect(found.single.label, 'Place de la Mairie');
    expect(found.single.lat, 48.1);
    expect(found.single.lng, -1.6);
    expect(requests.single.url.queryParameters['q'], 'place de la mairie');
    expect(requests.single.headers['User-Agent'], 'app.bountytrail.bounty_trail');
    await service.search('place de la mairie');
    expect(requests.length, 1);
  });

  test('une erreur du serveur est signalée', () async {
    final service = AddressService(client: MockClient((_) async => http.Response('', 429)));
    await expectLater(service.search('rue inconnue'), throwsA(isA<http.ClientException>()));
  });
}
