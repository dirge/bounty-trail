import 'dart:convert';

import 'package:http/http.dart' as http;

/// Lieu trouvé pour une adresse saisie.
class AddressMatch {
  const AddressMatch({required this.label, required this.lat, required this.lng});

  final String label;
  final double lat;
  final double lng;
}

/// Recherche d'adresse avec Nominatim (OpenStreetMap). Conditions d'usage à respecter
/// (https://operations.osmfoundation.org/policies/nominatim/) : recherche sur validation
/// seulement (jamais pendant la frappe), au plus une requête par seconde, appli identifiée
/// par son User-Agent, réponses gardées en mémoire.
class AddressService {
  const AddressService({this.client});

  final http.Client? client; // remplacé dans les tests

  static final _cache = <String, List<AddressMatch>>{};
  static DateTime _nextAllowed = DateTime(0);

  Future<List<AddressMatch>> search(String query) async {
    final q = query.trim();
    final cached = _cache[q];
    if (cached != null) return cached;
    final now = DateTime.now();
    final at = now.isAfter(_nextAllowed) ? now : _nextAllowed;
    _nextAllowed = at.add(const Duration(seconds: 1));
    if (at.isAfter(now)) await Future<void>.delayed(at.difference(now));

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {'q': q, 'format': 'jsonv2', 'limit': '5'});
    final headers = {'User-Agent': 'app.bountytrail.bounty_trail', 'Accept-Language': 'fr'};
    final res = await (client?.get(uri, headers: headers) ?? http.get(uri, headers: headers))
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', uri);
    final list = jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>;
    return _cache[q] = [
      for (final m in list.cast<Map<String, dynamic>>())
        AddressMatch(label: m['display_name'] as String, lat: double.parse(m['lat'] as String), lng: double.parse(m['lon'] as String)),
    ];
  }
}
