import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Circle;
import 'package:material_ui/material_ui.dart';

import '../services/game_service.dart';
import '../theme.dart';

/// Carte OpenStreetMap : ma propre position (point de la couleur du rôle) et, pendant une
/// apparition, le cercle du fugitif. La zone de jeu est un simple contour. On n'affiche jamais d'autre joueur.
class HuntMap extends StatefulWidget {
  /// Remplace les tuiles OpenStreetMap par un fond neutre. Réservé aux tests de captures
  /// d'écran en CI, où le réseau n'est pas disponible ; toujours `false` dans l'appli.
  static bool neutralBackground = false;

  /// Fournisseur de tuiles de remplacement, réservé aux tests de captures d'écran ; `null` dans l'appli.
  static TileProvider? testTileProvider;
  static String testReload = '';

  const HuntMap({super.key, this.me, this.circle, this.meColor = AppColors.hunter, this.alerts = const [], this.zone, this.overview = false, this.clue});

  final LatLng? me;
  final Circle? circle;
  final Color meColor;
  final GameZone? zone;
  final Clue? clue; // indice à cercle (zone chaude ou cercle serré)
  final bool overview; // salle d'attente : carte fixe, cadrée sur toute la zone
  final List<LatLng> alerts; // joueurs en difficulté (bouton d'alerte)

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
    final z = widget.zone;
    if (widget.overview) {
      final o = old.zone;
      if (z != null && (o == null || o.lat != z.lat || o.lng != z.lng || o.radiusM != z.radiusM)) {
        _controller.fitCamera(_zoneFit(z));
      }
      return;
    }
    final bought = widget.clue;
    if (bought?.circle != null && bought!.at != old.clue?.at) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit(bought.circle!);
      });
      return;
    }
    final c = widget.circle;
    if (c != null && old.circle == null) {
      // Le cercle vient d'apparaître : on cadre dessus (et sur moi s'il est là).
      // Après la mise en page : le bandeau vient de changer de hauteur, donc la carte aussi.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fit(c);
      });
    } else if (widget.alerts.isNotEmpty && old.alerts.isEmpty) {
      _controller.move(widget.alerts.first, 17);
    } else if (c == null && old.me == null && widget.me != null && widget.alerts.isEmpty) {
      _controller.move(widget.me!, 16);
    }
  }

  /// Contour de la moitié indiquée du cercle ; tout le cercle si [half] est null (cercle serré).
  List<LatLng> _half(Circle c, String? half) {
    const dist = Distance();
    final center = LatLng(c.lat, c.lng);
    // Caps en degrés, à partir du nord dans le sens des aiguilles d'une montre.
    final (from, sweep) = switch (half) {
      'nord' => (-90, 180),
      'est' => (0, 180),
      'sud' => (90, 180),
      'ouest' => (180, 180),
      _ => (0, 360),
    };
    return [for (var a = 0; a <= sweep; a += 10) dist.offset(center, c.radiusM, from + a > 180 ? from + a - 360 : from + a)];
  }

  CameraFit _zoneFit(GameZone z) {
    const dist = Distance();
    final center = LatLng(z.lat, z.lng);
    return CameraFit.coordinates(
      coordinates: [for (final bearing in [0, 90, 180, 270]) dist.offset(center, z.radiusM, bearing)],
      padding: const EdgeInsets.all(16),
      maxZoom: 18,
    );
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
    final alert = widget.alerts.firstOrNull;
    final z = widget.zone;
    final start = alert ?? (c != null ? LatLng(c.lat, c.lng) : (me ?? const LatLng(46.6, 2.5)));
    return FlutterMap(
      mapController: _controller,
      options: MapOptions(
        backgroundColor: const Color(0xFF2A2F31),
        // Carte fixe dans la salle d'attente : elle ne doit pas capter le défilement de la page.
        interactionOptions: InteractionOptions(flags: widget.overview ? InteractiveFlag.none : InteractiveFlag.all),
        initialCameraFit: widget.overview && z != null ? _zoneFit(z) : null,
        initialCenter: start,
        initialZoom: c != null || me != null || alert != null ? 16 : 5,
        onMapReady: () {
          _ready = true;
          if (c != null) _fit(c);
        },
      ),
      children: [
        if (HuntMap.neutralBackground)
          const ColoredBox(color: Color(0xFF2A2F31), child: SizedBox.expand())
        else
          // Les tuiles OpenStreetMap sont claires : on les assombrit à l'affichage.
          darkModeTilesContainerBuilder(
            context,
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'app.bountytrail.bounty_trail',
              tileProvider: HuntMap.testTileProvider,
              additionalOptions: {'r': HuntMap.testReload},
              tileDisplay: HuntMap.testTileProvider != null ? const TileDisplay.instantaneous() : const TileDisplay.fadeIn(),
            ),
          ),
        if (z != null)
          CircleLayer(circles: [
            CircleMarker(
              point: LatLng(z.lat, z.lng),
              radius: z.radiusM,
              useRadiusInMeter: true,
              color: Colors.transparent,
              borderColor: AppColors.ink,
              borderStrokeWidth: 2,
            ),
          ]),
        if (widget.clue?.circle case final clueCircle?)
          CircleLayer(circles: [
            CircleMarker(
              point: LatLng(clueCircle.lat, clueCircle.lng),
              radius: clueCircle.radiusM,
              useRadiusInMeter: true,
              color: Colors.transparent,
              borderColor: AppColors.circle,
              borderStrokeWidth: 3,
            ),
          ]),
        if (widget.clue case Clue(:final circle?, :final half))
          PolygonLayer(polygons: [
            Polygon(points: _half(circle, half), color: AppColors.circle.withValues(alpha: 0.4)),
          ]),
        if (c != null)
          CircleLayer(circles: [
            CircleMarker(
              point: LatLng(c.lat, c.lng),
              radius: c.radiusM,
              useRadiusInMeter: true,
              color: AppColors.circle.withValues(alpha: 0.3),
              borderColor: AppColors.circle,
              borderStrokeWidth: 4,
            ),
          ]),
        if (me != null)
          MarkerLayer(markers: [
            Marker(
              point: me,
              width: 22,
              height: 22,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.meColor,
                  shape: BoxShape.circle,
                  border: const Border.fromBorderSide(BorderSide(color: Color(0xFFFFFFFF), width: 3)),
                ),
              ),
            ),
          ]),
        if (widget.alerts.isNotEmpty)
          MarkerLayer(markers: [
            for (final point in widget.alerts)
              Marker(point: point, width: 44, height: 44, child: const Icon(Icons.sos, size: 44, color: AppColors.circle)),
          ]),
        const Align(
          alignment: Alignment.bottomRight,
          child: ColoredBox(
            color: AppColors.background,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              child: Text('© contributeurs OpenStreetMap', style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ),
          ),
        ),
      ],
    );
  }
}
