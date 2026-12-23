import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/lang.dart';
import '../core/config.dart';
import '../core/settings.dart';
import '../core/theme.dart';

typedef Spot = ({double lat, double lng});

class MapPin {
  const MapPin(this.at, this.child, {this.size = 40, this.onTap, this.label});
  final Spot at;
  final Widget child;
  final double size;
  final VoidCallback? onTap;
  final String? label;
}

class MapRing {
  const MapRing(this.at, this.radius, this.color, {this.fill = .12, this.width = 2});
  final Spot at;
  final double radius, fill, width;
  final Color color;
}

class MapMover {
  final _c = MapController();
  void go(Spot s, [double? zoom]) => _c.move(LatLng(s.lat, s.lng), zoom ?? _c.camera.zoom);
}

/// The only file that knows which map library is used. Screens deal in [MapPin] and [MapRing].
class GameMap extends StatelessWidget {
  const GameMap({super.key, required this.center, required this.radius, this.pins = const [], this.rings = const [], this.route = const [], this.mover, this.onTap});
  final Spot center;
  final double radius;
  final List<MapPin> pins;
  final List<MapRing> rings;
  final List<Spot> route;
  final MapMover? mover;
  final void Function(Spot)? onTap;

  static double zoomFor(double r) => r <= 60 ? 18 : r <= 130 ? 17 : r <= 300 ? 16 : r <= 700 ? 15 : 14;

  /// Inverts light tiles into a dark violet map without needing a paid dark tile set.
  static const _night = ColorFilter.matrix([-.30, -.55, -.10, 0, 255, -.28, -.55, -.10, 0, 248, -.28, -.52, -.14, 0, 260, 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) {
    LatLng ll(Spot s) => LatLng(s.lat, s.lng);
    return FlutterMap(
      mapController: mover?._c,
      options: MapOptions(
          initialCenter: ll(center), initialZoom: zoomFor(radius), minZoom: 3, maxZoom: 20, backgroundColor: C.bg,
          interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
          onTap: onTap == null ? null : (_, p) => onTap!((lat: p.latitude, lng: p.longitude))),
      children: [
        TileLayer(
            urlTemplate: AppConfig.tileUrl, userAgentPackageName: 'com.huntedgame.hunted', maxNativeZoom: 19,
            tileDisplay: Settings.instance.batterySaver ? const TileDisplay.instantaneous() : const TileDisplay.fadeIn(),
            tileBuilder: Settings.instance.darkMap ? (_, w, _) => ColorFiltered(colorFilter: _night, child: w) : null),
        CircleLayer(circles: [
          for (final r in rings)
            CircleMarker(point: ll(r.at), radius: r.radius, useRadiusInMeter: true, color: r.color.withValues(alpha: r.fill), borderColor: r.color, borderStrokeWidth: r.width)
        ]),
        if (route.length > 1) PolylineLayer(polylines: [Polyline(points: [for (final s in route) ll(s)], strokeWidth: 5, color: C.teal)]),
        MarkerLayer(markers: [
          for (final p in pins)
            Marker(
                point: ll(p.at), width: p.size, height: p.size,
                child: Semantics(label: p.label == null ? null : tr(p.label!), button: p.onTap != null, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: p.onTap, child: p.child)))
        ]),
        Align(
            alignment: Alignment.bottomLeft,
            child: Container(
                color: C.bg.withValues(alpha: .7), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: const Text(AppConfig.tileCredit, raw: true, style: TextStyle(fontSize: 10, color: C.text)))),
      ],
    );
  }
}
