// Route Planner item: a walking route to the objective the player paid for.
import { admin, isUuid, json, player } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const user = await player(req);
  if (!user) return json({ error: "NOT_SIGNED_IN" }, 401);
  const { match } = await req.json().catch(() => ({}));
  if (!isUuid(match)) return json({ error: "NO_MATCH" }, 400);
  const { data: r } = await admin().rpc("service_route", { m: match, u: user });
  if (!r) return json({ error: "NOT_OWNED" }, 403);
  const base = Deno.env.get("ROUTING_URL") ?? "https://routing.openstreetmap.de/routed-foot/route/v1/foot";
  try {
    const res = await fetch(
      `${base}/${r.from[1]},${r.from[0]};${r.to[1]},${r.to[0]}?overview=full&geometries=geojson`,
      { headers: { "user-agent": "hunted-game-server/1.0" }, signal: AbortSignal.timeout(12000) },
    );
    if (!res.ok) throw new Error(String(res.status));
    const line = (await res.json()).routes?.[0]?.geometry?.coordinates;
    if (!line) throw new Error("no route");
    return json({ route: line.map(([lng, lat]: number[]) => [lat, lng]) });
  } catch (e) {
    console.error("route", e);
    return json({ error: "ROUTE_UNAVAILABLE" }, 502);
  }
});
