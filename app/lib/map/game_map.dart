import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/config.dart';
import '../core/lang.dart';
import '../core/motion.dart';
import '../core/settings.dart';
import '../core/theme.dart';

typedef Spot = ({double lat, double lng});

class MapPin {
  const MapPin(this.at, this.child, {this.size = 40, this.onTap, this.label, this.glide});
  final Spot at;
  final Widget child;
  final double size;
  final VoidCallback? onTap;
  final String? label;

  /// Things that walk have a name here, so they glide to their next position instead of jumping.
  final String? glide;
}

class MapRing {
  const MapRing(this.at, this.radius, this.color, {this.fill = .12, this.width = 2, this.glide});
  final Spot at;
  final double radius, fill, width;
  final Color color;
  final String? glide;
}

class MapMover {
  final _c = MapController();
  _GameMapState? _map;

  /// Moves the map there smoothly. With [radius] it also zooms so that circle fills the screen.
  void go(Spot s, [double? radius]) => _map?._fly(LatLng(s.lat, s.lng), radius == null ? _c.camera.zoom : GameMap.zoomFor(radius, s.lat, _c.camera.nonRotatedSize));
}

/// The only file that knows which map library is used. Screens deal in [MapPin] and [MapRing].
class GameMap extends StatefulWidget {
  const GameMap({super.key, required this.center, required this.radius, this.pins = const [], this.rings = const [], this.route = const [], this.mover, this.onTap});
  final Spot center;
  final double radius;
  final List<MapPin> pins;
  final List<MapRing> rings;
  final List<Spot> route;
  final MapMover? mover;
  final void Function(Spot)? onTap;

  /// The zoom at which a circle of [r] metres nearly fills the width of the map.
  static double zoomFor(double r, double lat, Size z) => (log(max(100, z.shortestSide) * .88 * 156543.034 * cos(lat * pi / 180) / (2 * r)) / ln2).clamp(3, 19).toDouble();

  @override
  State<GameMap> createState() => _GameMapState();
}

class _GameMapState extends State<GameMap> with TickerProviderStateMixin {
  /// Inverts light tiles into a dark violet map without needing a paid dark tile set.
  static const _night = ColorFilter.matrix([-.30, -.55, -.10, 0, 255, -.28, -.55, -.10, 0, 248, -.28, -.52, -.14, 0, 260, 0, 0, 0, 1, 0]);

  late final _walk = AnimationController(vsync: this, duration: const Duration(milliseconds: 550), value: 1);
  late final _camera = AnimationController(vsync: this, duration: const Duration(milliseconds: 450))..addListener(_onCamera);
  final _from = <String, Spot>{}, _to = <String, Spot>{};
  late LatLng _flyFrom, _flyTo;
  double _zoomFrom = 0, _zoomTo = 0;

  @override
  void initState() {
    super.initState();
    widget.mover?._map = this;
    _targets().forEach((k, v) => _from[k] = _to[k] = v);
  }

  @override
  void didUpdateWidget(GameMap old) {
    super.didUpdateWidget(old);
    widget.mover?._map = this;
    final next = _targets();
    if (next.entries.every((e) => _to[e.key] == e.value) && next.length == _to.length) return;
    final shown = {for (final k in next.keys) k: _to.containsKey(k) ? _now(k) : next[k]!};
    _from
      ..clear()
      ..addAll(shown);
    _to
      ..clear()
      ..addAll(next);
    // Battery saver skips the extra frames.
    still(context) || Settings.instance.batterySaver ? _walk.value = 1 : _walk.forward(from: 0);
  }

  @override
  void dispose() {
    if (widget.mover?._map == this) widget.mover!._map = null;
    _walk.dispose();
    _camera.dispose();
    super.dispose();
  }

  Map<String, Spot> _targets() => {for (final r in widget.rings) if (r.glide != null) r.glide!: r.at, for (final p in widget.pins) if (p.glide != null) p.glide!: p.at};

  Spot _now(String k) {
    final a = _from[k]!, b = _to[k]!, v = Curves.easeOut.transform(_walk.value);
    // A jump across the map is a corrected position, not a walk.
    if ((a.lat - b.lat).abs() + (a.lng - b.lng).abs() > .002) return b;
    return (lat: a.lat + (b.lat - a.lat) * v, lng: a.lng + (b.lng - a.lng) * v);
  }

  LatLng _ll(Spot s, [String? glide]) {
    final p = glide == null ? s : _now(glide);
    return LatLng(p.lat, p.lng);
  }

  void _fly(LatLng to, double zoom) {
    final c = widget.mover!._c;
    if (still(context)) {
      c.move(to, zoom);
      return;
    }
    _flyFrom = c.camera.center;
    _zoomFrom = c.camera.zoom;
    _flyTo = to;
    _zoomTo = zoom;
    _camera.forward(from: 0);
  }

  void _onCamera() {
    final v = Curves.easeInOutCubic.transform(_camera.value);
    widget.mover?._c.move(LatLng(_flyFrom.latitude + (_flyTo.latitude - _flyFrom.latitude) * v, _flyFrom.longitude + (_flyTo.longitude - _flyFrom.longitude) * v), _zoomFrom + (_zoomTo - _zoomFrom) * v);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = TileLayer(
        urlTemplate: AppConfig.tileUrl, userAgentPackageName: 'com.huntedgame.hunted', maxNativeZoom: 19,
        tileDisplay: Settings.instance.batterySaver ? const TileDisplay.instantaneous() : const TileDisplay.fadeIn());
    return RepaintBoundary(
        child: Listener(
            onPointerDown: (_) => _camera.stop(), // A finger on the map always wins.
            child: LayoutBuilder(builder: (_, box) => FlutterMap(
              mapController: widget.mover?._c,
              options: MapOptions(
                  initialCenter: _ll(widget.center), initialZoom: GameMap.zoomFor(widget.radius, widget.center.lat, box.biggest), minZoom: 3, maxZoom: 20, backgroundColor: C.bg,
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
                  onTap: widget.onTap == null ? null : (_, p) => widget.onTap!((lat: p.latitude, lng: p.longitude))),
              children: [
                // One filter over the whole layer; one per tile made panning stutter.
                RepaintBoundary(child: Settings.instance.darkMap ? ColorFiltered(colorFilter: _night, child: tiles) : tiles),
                AnimatedBuilder(
                    animation: _walk,
                    builder: (_, _) => CircleLayer(circles: [
                          for (final r in widget.rings)
                            CircleMarker(point: _ll(r.at, r.glide), radius: r.radius, useRadiusInMeter: true, color: r.color.withValues(alpha: r.fill), borderColor: r.color, borderStrokeWidth: r.width)
                        ])),
                if (widget.route.length > 1) PolylineLayer(polylines: [Polyline(points: [for (final s in widget.route) _ll(s)], strokeWidth: 6, color: C.teal, borderStrokeWidth: 2, borderColor: C.bg)]),
                AnimatedBuilder(
                    animation: _walk,
                    builder: (_, _) => MarkerLayer(markers: [
                          for (final p in widget.pins)
                            Marker(
                                point: _ll(p.at, p.glide), width: p.size, height: p.size,
                                child: Semantics(
                                    label: p.label == null ? null : tr(p.label!), button: p.onTap != null,
                                    // Pins that do nothing let taps through to whatever is under them.
                                    child: p.onTap == null ? IgnorePointer(child: p.child) : GestureDetector(behavior: HitTestBehavior.opaque, onTap: p.onTap, child: p.child)))
                        ])),
                Align(
                    alignment: Alignment.bottomLeft,
                    child: Container(
                        color: C.bg.withValues(alpha: .7), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: const Text(AppConfig.tileCredit, raw: true, style: TextStyle(fontSize: 10, color: C.text)))),
              ],
            ))));
  }
}
