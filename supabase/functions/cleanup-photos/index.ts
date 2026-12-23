// Scheduled job: deletes match photos an hour after the match. Call with header x-cron-secret.
import { admin, json } from "../_shared/http.ts";

Deno.serve(async (req) => {
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || req.headers.get("x-cron-secret") !== secret) return json({ error: "FORBIDDEN" }, 403);
  const db = admin();
  const { data } = await db.rpc("service_expired_photos");
  const paths = (data ?? []) as string[];
  if (paths.length) {
    const { error } = await db.storage.from("match-photos").remove(paths);
    if (error) return json({ error: error.message }, 500);
    await db.rpc("service_forget_photos", { paths });
  }
  return json({ deleted: paths.length });
});
