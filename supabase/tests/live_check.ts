// Checks a real Supabase project from the outside, the way phones use it.
// Creates four temporary players, plays the start of a match, then deletes them.
// Needs SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and SUPABASE_SECRET_KEY in the environment.
import { createClient } from "npm:@supabase/supabase-js@2";

const url = Deno.env.get("SUPABASE_URL")!, pub = Deno.env.get("SUPABASE_PUBLISHABLE_KEY")!;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(url, Deno.env.get("SUPABASE_SECRET_KEY")!, opts);
let bad = 0;
const ok = (pass: unknown, what: string, more: unknown = "") => {
  if (!pass) bad++;
  console.log(pass ? "PASS" : "FAIL", what, pass ? "" : more);
};
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
// deno-lint-ignore no-explicit-any
type Any = any;
const tag = crypto.randomUUID().slice(0, 6), ids: string[] = [], phones: Any[] = [];
const call = async (c: Any, fn: string, args = {}) => {
  const { data, error } = await c.rpc(fn, args);
  return { data, error: error?.message as string | undefined };
};
const lat = 42.6828, lng = 23.3445; // a large public park

try {
  const nobody = createClient(url, pub, opts);
  ok((await call(nobody, "create_party")).error, "signed-out visitors cannot create a party");
  ok((await call(nobody, "username_available", { name: `T${tag}x` })).data === true, "username check works before sign-in");
  for (let i = 0; i < 4; i++) {
    const email = `hunted-${tag}-${i}@example.com`, password = crypto.randomUUID();
    const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { username: `T${tag}_${i}` } });
    if (error) throw error;
    ids.push(data.user!.id);
    const c = createClient(url, pub, opts);
    const s = await c.auth.signInWithPassword({ email, password });
    if (s.error) throw s.error;
    phones.push(c);
  }
  ok(true, "four players sign in");
  const prof = await call(phones[0], "my_profile");
  ok(prof.data?.username === `T${tag}_0`, "profile is created on sign-up", prof);
  for (const p of phones) await call(p, "accept_safety");
  const party = await call(phones[0], "create_party");
  ok(party.data, "party created", party);
  const code = (await call(phones[0], "party_state")).data?.code;
  let pulses = 0;
  const live = phones[0].channel("t").on("postgres_changes", { event: "*", schema: "public", table: "party_pulse" }, () => pulses++);
  const up = await new Promise((r) => { live.subscribe((s: string) => s === "SUBSCRIBED" && r(true)); setTimeout(() => r(false), 10000); });
  ok(up, "live connection opens");
  await wait(3000);
  for (const p of phones.slice(1)) {
    const j = await call(p, "join_party", { party_code: code });
    if (j.error) ok(false, "join by code", j);
  }
  for (const p of phones) await call(p, "set_ready", { is_ready: true });
  const st = await call(phones[0], "party_state");
  ok(JSON.stringify(st.data).includes(`T${tag}_3`), "all four are in the party", st);
  await wait(3000);
  ok(pulses > 0, `lobby updates arrive live (${pulses})`);
  const area = await call(phones[0], "set_area", { new_lat: lat, new_lng: lng, new_radius: 250 });
  ok(!area.error, "area set", area);
  let pts = await phones[0].functions.invoke("safe-points", { body: {} });
  if (pts.data?.ask) {
    const map = await fetch(pts.data.ask.server, { method: "POST", body: new URLSearchParams({ data: pts.data.ask.query }) });
    ok(map.ok, "map server answers the phone", map.status);
    pts = await phones[0].functions.invoke("safe-points", { body: { ways: map.ok ? (await map.json()).elements : [] } });
  }
  ok(pts.data?.stored > 0, `real map points found (${JSON.stringify(pts.data)})`, pts.error && await pts.error.context?.text?.());
  if (!pts.data?.stored) for (let i = 0; i < 24; i++) await call(phones[0], "add_safe_point", { at_lat: lat + (i % 5 - 2) * 0.0004, at_lng: lng + (Math.floor(i / 5) - 2) * 0.0005 });
  for (const p of phones) await call(p, "set_ready", { is_ready: true });
  const start = await call(phones[0], "start_match");
  ok(!start.error, "match starts", start);
  const m = (await call(phones[0], "party_state")).data?.match_id ?? start.data;
  const states = await Promise.all(phones.map((p) => call(p, "match_state", { m })));
  ok(states.every((s) => s.data), "every player sees the match", states.find((s) => !s.data));
  ok(states.filter((s) => JSON.stringify(s.data).includes('"killer"')).length >= 1, "someone is the Killer");
  const beat = await call(phones[0], "heartbeat", { m, at_lat: lat, at_lng: lng, accuracy: 8 });
  ok(!beat.error, "position accepted", beat);
  const jpg = new Blob([new Uint8Array([255, 216, 255, 217])], { type: "image/jpeg" });
  const path = `${ids[0]}/test.jpg`;
  ok(!(await phones[0].storage.from("avatars").upload(path, jpg)).error, "own profile photo uploads");
  ok((await phones[1].storage.from("avatars").upload(`${ids[0]}/x.jpg`, jpg)).error, "someone else's photo folder is refused");
  await phones[0].storage.from("avatars").remove([path]);
  const radio = await phones[0].functions.invoke("radio", { body: { match: m, m } });
  console.log("INFO radio without LiveKit:", radio.error ? await radio.error.context?.text?.() : "answered");
  const tables = await phones[0].schema("game").from("players").select("*");
  ok(tables.error, "phones cannot read the hidden game tables");
} catch (e) {
  ok(false, "stopped", e);
} finally {
  for (const p of phones) await call(p, "leave_party");
  let left = 0;
  for (const id of ids) if ((await admin.auth.admin.deleteUser(id)).error) left++;
  ok(left === 0, "temporary players deleted");
  console.log(bad ? `${bad} FAILED` : "ALL PASSED");
  Deno.exit(bad ? 1 : 0);
}
