import 'package:bounty_trail/services/address_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('compose les libellés, lit longitude puis latitude et ne redemande pas', () async {
    final requests = <http.Request>[];
    final service = AddressService(client: MockClient((r) async {
      requests.add(r);
      return http.Response(
          '{"features":['
          '{"properties":{"name":"Mairie","housenumber":"1","street":"Rue Haute","postcode":"35000","city":"Rennes","country":"France"},'
          '"geometry":{"coordinates":[-1.6,48.1]}},'
          '{"properties":{"name":"Rennes","city":"Rennes"},"geometry":{"coordinates":[-1.7,48]}}]}',
          200);
    }));
    final found = await service.search(' mairie ren ');
    expect(found.first.label, 'Mairie, 1 Rue Haute, 35000 Rennes, France');
    expect(found.first.lat, 48.1);
    expect(found.first.lng, -1.6);
    expect(found.last.label, 'Rennes');
    expect(requests.single.url.host, 'photon.komoot.io');
    expect(requests.single.url.queryParameters['q'], 'mairie ren');
    expect(requests.single.headers['User-Agent'], 'app.bountytrail.bounty_trail');
    await service.search('mairie ren');
    expect(requests.length, 1);
  });

  test('une erreur du serveur est signalée', () async {
    final service = AddressService(client: MockClient((_) async => http.Response('', 429)));
    await expectLater(service.search('rue inconnue'), throwsA(isA<http.ClientException>()));
  });
}
