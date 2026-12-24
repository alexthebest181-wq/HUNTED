// Team radio. Each team has its own LiveKit room, and only living players get a token for theirs.
import { AccessToken, RoomServiceClient } from "npm:livekit-server-sdk@2";
import { admin, isUuid, json, player } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const user = await player(req);
  if (!user) return json({ error: "NOT_SIGNED_IN" }, 401);
  const url = Deno.env.get("LIVEKIT_URL"), key = Deno.env.get("LIVEKIT_API_KEY"), secret = Deno.env.get("LIVEKIT_API_SECRET");
  if (!url || !key || !secret) return json({ error: "RADIO_NOT_CONFIGURED" }, 503);
  const { match, action } = await req.json().catch(() => ({}));
  if (!isUuid(match)) return json({ error: "NO_MATCH" }, 400);
  const db = admin();

  if (action === "sync") {
    // Any phone may report a change; the database alone decides who must be off the air.
    const { data: out } = await db.rpc("service_radio_out", { m: match });
    const rooms = new RoomServiceClient(url.replace(/^ws/, "http"), key, secret);
    await Promise.all(
      (out ?? []).map((p: { user: string; team: string }) =>
        rooms.removeParticipant(`${match}:${p.team}`, p.user).catch(() => {})
      ),
    );
    return json({ ok: true });
  }

  const { data: me } = await db.rpc("service_radio", { m: match, u: user });
  if (!me) return json({ error: "NO_RADIO" }, 403);
  // The token only has to live long enough to join.
  const token = new AccessToken(key, secret, { identity: user, name: me.name, ttl: "2m" });
  token.addGrant({ roomJoin: true, room: `${match}:${me.team}`, canPublish: true, canSubscribe: true, canPublishData: false });
  return json({ url, token: await token.toJwt() });
});
