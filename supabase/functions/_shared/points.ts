export type Way = { tags?: Record<string, string>; geometry?: { lat: number; lon: number }[] };
export type Area = { lat: number; lng: number; radius: number };

/** Only ways that are public and made for walking. Roads, buildings, water and private land are never requested. */
export function overpassQuery(a: Area): string {
  const near = `(around:${Math.round(a.radius)},${a.lat},${a.lng})`;
  const open =
    '["access"!~"^(private|no|customers|permit)$"]["foot"!~"^(no|private)$"]["indoor"!="yes"]["tunnel"!~"."]["bridge"!~"."]["layer"!~"."]';
  return `[out:json][timeout:15];(way["highway"~"^(footway|path|pedestrian)$"]["footway"!~"^(crossing|traffic_island)$"]${open}${near};);out tags geom;`;
}

const ok = (t: Record<string, string> = {}) =>
  !["private", "no", "customers", "permit"].includes(t.access ?? "") && !["no", "private"].includes(t.foot ?? "") &&
  !["crossing", "traffic_island"].includes(t.footway ?? "") && !t.tunnel && !t.bridge &&
  !(t.sac_scale && t.sac_scale !== "hiking") && !["bad", "horrible", "no"].includes(t.trail_visibility ?? "");

/** Samples spots every few metres along the paths, away from their ends, where paths usually meet roads. */
export function samplePoints(ways: Way[], a: Area, step = 6, endGap = 8): [number, number][] {
  const mLat = 111320, mLng = 111320 * Math.cos((a.lat * Math.PI) / 180);
  const out: [number, number][] = [];
  for (const w of ways) {
    if (!ok(w.tags) || !w.geometry || w.geometry.length < 2) continue;
    const g = w.geometry;
    const seg = g.slice(1).map((p, i) => Math.hypot((p.lat - g[i].lat) * mLat, (p.lon - g[i].lon) * mLng));
    const total = seg.reduce((x, y) => x + y, 0);
    for (let d = endGap; d <= total - endGap; d += step) {
      let i = 0, rest = d;
      while (i < seg.length - 1 && rest > seg[i]) rest -= seg[i++];
      const f = seg[i] ? rest / seg[i] : 0;
      const lat = g[i].lat + (g[i + 1].lat - g[i].lat) * f, lng = g[i].lon + (g[i + 1].lon - g[i].lon) * f;
      if (Math.hypot((lat - a.lat) * mLat, (lng - a.lng) * mLng) <= a.radius * 0.92) {
        out.push([+lat.toFixed(6), +lng.toFixed(6)]);
      }
    }
  }
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}
