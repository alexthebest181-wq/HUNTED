// Host asks for candidate objective spots: public walking paths from OpenStreetMap inside the chosen area.
import { admin, json, player } from "../_shared/http.ts";
import { overpassQuery, samplePoints } from "../_shared/points.ts";

Deno.serve(async (req) => {
  const user = await player(req);
  if (!user) return json({ error: "NOT_SIGNED_IN" }, 401);
  const db = admin();
  const { data: area } = await db.rpc("service_party_area", { host: user });
  if (!area) return json({ error: "NO_AREA" }, 400);
  let ways;
  try {
    const res = await fetch(Deno.env.get("OVERPASS_URL") ?? "https://overpass-api.de/api/interpreter", {
      method: "POST",
      body: new URLSearchParams({ data: overpassQuery(area) }),
      headers: { "user-agent": "hunted-game-server/1.0" },
      signal: AbortSignal.timeout(20000),
    });
    if (!res.ok) throw new Error(String(res.status));
    ways = (await res.json()).elements;
  } catch (e) {
    console.error("overpass", e);
    return json({ error: "MAP_DATA_UNAVAILABLE" }, 502);
  }
  const { data, error } = await db.rpc("service_store_points", { host: user, pts: samplePoints(ways, area) });
  return error ? json({ error: error.message }, 400) : json({ stored: data });
});
