import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Circle;
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';

/// Carte OpenStreetMap : ma propre position (point bleu) et, pendant une
/// apparition, le cercle du fugitif. On n'affiche jamais d'autre joueur.
class HuntMap extends StatefulWidget {
  /// Remplace les tuiles OpenStreetMap par un fond neutre. Réservé aux tests de captures
  /// d'écran en CI, où le réseau n'est pas disponible ; toujours `false` dans l'appli.
  static bool neutralBackground = false;

  const HuntMap({super.key, this.me, this.circle});

  final LatLng? me;
  final Circle? circle;

  @override
  State<HuntMap> createState() => _HuntMapState();
}

class _HuntMapState extends State<HuntMap> {
  final MapController _controller = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(HuntMap old) {
    super.didUpdateWidget(old);
    if (!_ready) return;
    final c = widget.circle;
    if (c != null && old.circle == null) {
      // Le cercle vient d'apparaître : on cadre dessus (et sur moi s'il est là).
      _fit(c);
    } else if (c == null && old.me == null && widget.me != null) {
      _controller.move(widget.me!, 16);
    }
  }

  void _fit(Circle c) {
    final center = LatLng(c.lat, c.lng);
    final dist = const Distance();
    final points = <LatLng>[
      dist.offset(center, c.radiusM * 1.3, 0),
      dist.offset(center, c.radiusM * 1.3, 90),
      dist.offset(center, c.radiusM * 1.3, 180),
      dist.offset(center, c.radiusM * 1.3, 270),
      if (widget.me != null) widget.me!,
    ];
    _controller.fitCamera(CameraFit.coordinates(coordinates: points, padding: const EdgeInsets.all(24), maxZoom: 18));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.circle;
    final me = widget.me;
    final start = c != null ? LatLng(c.lat, c.lng) : (me ?? const LatLng(46.6, 2.5));
    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        initialCenter: start,
        initialZoom: c != null || me != null ? 16 : 5,
        onMapReady: () {
          _ready = true;
          if (c != null) _fit(c);
        },
      ),
      children: [
        if (HuntMap.neutralBackground)
          const ColoredBox(color: Color(0xFFE8EEF2), child: SizedBox.expand())
        else
          TileLayer(
            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'app.bountytrail.bounty_trail',
          ),
        if (c != null)
          CircleLayer(circles: [
            CircleMarker(
              point: LatLng(c.lat, c.lng),
              radius: c.radiusM,
              useRadiusInMeter: true,
              color: const Color(0x33E53935),
              borderColor: const Color(0xFFE53935),
              borderStrokeWidth: 3,
            ),
          ]),
        if (me != null)
          MarkerLayer(markers: [
            Marker(
              point: me,
              width: 22,
              height: 22,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xFF1E88E5),
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(BorderSide(color: Color(0xFFFFFFFF), width: 3)),
                ),
              ),
            ),
          ]),
        const Align(
          alignment: Alignment.bottomRight,
          child: ColoredBox(
            color: Color(0xB3FFFFFF),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              child: Text('© contributeurs OpenStreetMap', style: TextStyle(fontSize: 10, color: Color(0xFF000000))),
            ),
          ),
        ),
      ],
    );
  }
}
