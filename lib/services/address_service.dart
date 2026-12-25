import 'dart:convert';

import 'package:http/http.dart' as http;

/// Lieu proposé pour une adresse saisie.
class AddressMatch {
  const AddressMatch({required this.label, required this.lat, required this.lng});

  final String label;
  final double lat;
  final double lng;
}

/// Suggestions d'adresses avec Photon (données OpenStreetMap), prévu pour la recherche pendant
/// la frappe. Serveur public gratuit, sans garantie, à usage modéré : l'appli attend une pause
/// dans la frappe et au moins [minLength] caractères, et garde les réponses en mémoire.
/// (Nominatim, l'autre service d'OpenStreetMap, interdit les suggestions.)
class AddressService {
  const AddressService({this.client});

  final http.Client? client; // remplacé dans les tests

  static const minLength = 3;
  static final _cache = <String, List<AddressMatch>>{};

  Future<List<AddressMatch>> search(String query) async {
    final q = query.trim();
    final cached = _cache[q];
    if (cached != null) return cached;

    final uri = Uri.https('photon.komoot.io', '/api/', {'q': q, 'limit': '5', 'lang': 'fr'});
    final headers = {'User-Agent': 'app.bountytrail.bounty_trail'};
    final res = await (client?.get(uri, headers: headers) ?? http.get(uri, headers: headers))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', uri);
    final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return _cache[q] = [
      for (final f in (body['features'] as List<dynamic>).cast<Map<String, dynamic>>()) _match(f),
    ];
  }

  static AddressMatch _match(Map<String, dynamic> feature) {
    final p = feature['properties'] as Map<String, dynamic>;
    final at = (feature['geometry'] as Map<String, dynamic>)['coordinates'] as List<dynamic>; // longitude, latitude
    String join(List<Object?> parts, String separator) => parts.whereType<String>().join(separator);
    final street = join([p['housenumber'], p['street']], ' ');
    final town = join([p['postcode'], p['city']], ' ');
    final parts = <String>{
      for (final part in [p['name'] as String?, street, town, p['country'] as String?])
        if (part != null && part.isNotEmpty) part,
    };
    return AddressMatch(label: parts.join(', '), lat: (at[1] as num).toDouble(), lng: (at[0] as num).toDouble());
  }
}
