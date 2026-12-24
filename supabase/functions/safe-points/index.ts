// Host asks for candidate objective spots: public walking paths from OpenStreetMap inside the chosen area.
// The free public map server refuses cloud servers, so by default the host's phone downloads the map data
// ("ask" below) and sends it back. The spots are still picked here, and the database checks every distance.
import { admin, json, player } from "../_shared/http.ts";
import { overpassQuery, samplePoints, type Way } from "../_shared/points.ts";

Deno.serve(async (req) => {
  const user = await player(req);
  if (!user) return json({ error: "NOT_SIGNED_IN" }, 401);
  const db = admin();
  const { data: area } = await db.rpc("service_party_area", { host: user });
  if (!area) return json({ error: "NO_AREA" }, 400);

  let { ways } = await req.json().catch(() => ({})) as { ways?: Way[] };
  if (!Array.isArray(ways)) {
    const query = overpassQuery(area), own = Deno.env.get("OVERPASS_URL");
    if (!own) return json({ ask: { server: "https://overpass-api.de/api/interpreter", query } });
    try {
      const res = await fetch(own, {
        method: "POST",
        body: new URLSearchParams({ data: query }),
        headers: { "user-agent": "hunted-game-server/1.0" },
        signal: AbortSignal.timeout(20000),
      });
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      ways = (await res.json()).elements as Way[];
    } catch (e) {
      console.error("overpass", e);
      return json({ error: "MAP_DATA_UNAVAILABLE" }, 502);
    }
  }
  const usable = ways.slice(0, 4000).filter((w) =>
    Array.isArray(w?.geometry) && w.geometry.every((p) => Number.isFinite(p?.lat) && Number.isFinite(p?.lon))
  );
  const { data, error } = await db.rpc("service_store_points", { host: user, pts: samplePoints(usable, area) });
  return error ? json({ error: error.message }, 400) : json({ stored: data });
});