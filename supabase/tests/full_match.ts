// Plays one complete match on a real Supabase project with four simulated phones that walk, solve
// puzzles, shop, sabotage, tag and escape. Real time, about 8 minutes. The temporary players are deleted.
// Needs SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY and SUPABASE_SECRET_KEY in the environment.
import { createClient } from "npm:@supabase/supabase-js@2";

const url = Deno.env.get("SUPABASE_URL")!, pub = Deno.env.get("SUPABASE_PUBLISHABLE_KEY")!;
const opts = { auth: { persistSession: false, autoRefreshToken: false } };
const admin = createClient(url, Deno.env.get("SUPABASE_SECRET_KEY")!, opts);
const t0 = Date.now();
let bad = 0;
const ok = (pass: unknown, what: string, more: unknown = "") => {
  if (!pass) bad++;
  console.log(`${String(Math.round((Date.now() - t0) / 1000)).padStart(4)}s`, pass ? "PASS" : "FAIL", what, pass ? "" : JSON.stringify(more));
};
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));
// deno-lint-ignore no-explicit-any
type Any = any;
const LAT = 42.6828, LNG = 23.3445; // a large public park
const mLat = 111320, mLng = 111320 * Math.cos(LAT * Math.PI / 180);
const metres = (a: Any, b: Any) => Math.hypot((a.lat - b.lat) * mLat, (a.lng - b.lng) * mLng);
const until = async (what: string, f: () => unknown, seconds: number) => {
  const end = Date.now() + seconds * 1000;
  while (Date.now() < end) {
    if (f()) return true;
    await wait(300);
  }
  ok(false, `waited too long: ${what}`);
  return false;
};

// ---- puzzle solvers, using only what a player sees ----
const rot = (m: number, n: number) => { for (let i = 0; i < n; i++) m = ((m << 1) & 15) | (m >> 3); return m; };
function circuit(n: number, tiles: number[]): number[] {
  const turns = Array(n * n).fill(0), seen = new Set<number>();
  const go = (c: number, port: number): boolean => {
    if (seen.has(c)) return false;
    seen.add(c);
    for (let r = 0; r < 4; r++) {
      const t = rot(tiles[c], r);
      if (!(t & port)) continue;
      const out = t - port;
      turns[c] = r;
      if (c === n * n - 1 && out === 2) return true;
      if ((out === 1 && c < n) || (out === 4 && c >= n * (n - 1)) || (out === 2 && c % n === n - 1) || (out === 8 && c % n === 0)) continue;
      const [step, next] = ({ 1: [-n, 4], 4: [n, 1], 2: [1, 8], 8: [-1, 2] } as Any)[out];
      if (go(c + step, next)) return true;
    }
    seen.delete(c);
    turns[c] = 0;
    return false;
  };
  go(0, 8);
  return turns;
}
function gears(start: number[], links: number[][]): number[][] {
  const from = new Map<string, [string, number[]] | null>([[start.join(), null]]), queue = [start];
  while (queue.length) {
    const g = queue.shift()!;
    if (g.every((x) => x === 0)) {
      const moves: number[][] = [];
      for (let k = from.get(g.join()); k; k = from.get(k[0])) moves.unshift(k[1]);
      return moves;
    }
    for (let i = 0; i < 4; i++) for (const d of [-1, 1]) {
      const n = [...g];
      n[i] = (n[i] + d + 8) % 8;
      for (const j of links[i]) n[j] = (n[j] - d + 8) % 8;
      if (!from.has(n.join())) { from.set(n.join(), [g.join(), [i, d]]); queue.push(n); }
    }
  }
  return [];
}
async function solve(kind: string, p: Any, send: (a: Any) => Promise<Any>): Promise<Any> {
  switch (kind) {
    case "circuit": case "circuit_adv": return await send(circuit(p.n, p.tiles));
    case "memory": case "memory_master": return await send(p.seq);
    case "signal": return await send([p.freq, p.gain]);
    case "gears": return await send(gears(p.gears, p.links));
    case "tiles": {
      const a = [...p.tiles], swaps: number[][] = [];
      for (let i = 0; i < 9; i++) while (a[i] !== i + 1) { const j = a[i] - 1; swaps.push([i, j]); [a[i], a[j]] = [a[j], a[i]]; }
      return await send(swaps);
    }
    case "override": {
      const n = p.clues.map((c: string) => (c.match(/\d+/g) ?? []).map(Number));
      const d3 = n[0][1] - n[0][2], d1 = d3 + n[1][1], d2 = n[2][2] - d1;
      return await send([d1, d2, d3, Math.abs(d1 - d2)]);
    }
    case "container": {
      const lo = [0, 0, 0], hi = [9, 9, 9];
      for (;;) {
        const g = lo.map((l, i) => (l + hi[i]) >> 1), r = await send(g);
        if (r.error || r.data?.ok) return r;
        r.data.hints.forEach((h: string, i: number) => { if (h === "higher") lo[i] = g[i] + 1; else if (h === "lower") hi[i] = g[i] - 1; else lo[i] = hi[i] = g[i]; });
        await wait(900);
      }
    }
  }
}

// ---- a phone: walks towards its target and reports its position like the app does ----
const beats: number[] = [];
class Phone {
  pos = { lat: LAT, lng: LNG };
  target: Any = null;
  s: Any = null;
  stop = false;
  kinds = new Set<string>();
  errors: string[] = [];
  near = 0;
  constructor(public db: Any, public id: string, public name: string) {}
  async rpc(fn: string, args = {}) {
    const { data, error } = await this.db.rpc(fn, args);
    return { data, error: error?.message as string | undefined };
  }
  async run(m: string) {
    let last = Date.now();
    while (!this.stop) {
      const now = Date.now(), dt = (now - last) / 1000;
      last = now;
      if (this.target) {
        const d = metres(this.pos, this.target), k = Math.min(1, 9 * dt / Math.max(d, .01));
        this.pos = { lat: this.pos.lat + (this.target.lat - this.pos.lat) * k, lng: this.pos.lng + (this.target.lng - this.pos.lng) * k };
      }
      const r = await this.rpc("heartbeat", { m, at_lat: this.pos.lat, at_lng: this.pos.lng, accuracy: 4, age_ms: 100, mocked: false });
      beats.push(Date.now() - now);
      if (r.error) this.errors.push(r.error);
      else {
        this.s = r.data;
        this.near = Math.max(this.near, r.data.proximity ?? 0);
        for (const e of r.data.events ?? []) this.kinds.add(e.kind);
      }
      await wait(Math.max(200, 1800 - (Date.now() - now)));
    }
  }
  go = async (to: Any, what: string, there: () => unknown = () => metres(this.pos, to) < 1) => {
    this.target = to;
    return await until(`${this.name} to reach ${what}`, () => this.s.status !== "alive" || this.s.phase === "ended" || (metres(this.pos, to) < 1 && there()), 120);
  };
}

const tag = crypto.randomUUID().slice(0, 6), phones: Phone[] = [], solvedKinds = new Set<string>();
const obj = (p: Phone, id: string) => p.s.objectives?.find((o: Any) => o.id === id);

async function objective(p: Phone, o: Any, m: string): Promise<boolean> {
  if (!await p.go(o, "an objective", () => obj(p, o.id)?.in_range)) return false;
  for (let tries = 0; tries < 30; tries++) {
    if (p.s.status !== "alive" || p.s.phase === "ended") return false;
    const st = await p.rpc("start_objective", { m, objective: o.id });
    if (st.error === "SABOTAGED") { await wait(3000); continue; }
    if (st.error) { ok(false, "start objective", st); return false; }
    const r = st.data.solved ? { data: { ok: true } } : await solve(st.data.kind, st.data.puzzle, (answer) => p.rpc("submit_objective", { m, objective: o.id, answer }));
    if (r.error === "SABOTAGED") { await wait(3000); continue; }
    ok(r.data?.ok, `${p.name} solves ${st.data.kind}`, r);
    if (!r.data?.ok) return false;
    solvedKinds.add(st.data.kind);
    return await until(`${st.data.kind} to finish`, () => p.s.status !== "alive" || !obj(p, o.id) || obj(p, o.id).done, 90);
  }
  return false;
}

const runs: Promise<void>[] = [];
try {
  for (let i = 0; i < 4; i++) {
    const email = `hunted-${tag}-${i}@example.com`, password = crypto.randomUUID();
    const { data, error } = await admin.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { username: `F${tag}_${i}` } });
    if (error) throw error;
    const c = createClient(url, pub, opts), p = new Phone(c, data.user!.id, `P${i}`);
    phones.push(p);
    const s = await c.auth.signInWithPassword({ email, password });
    if (s.error) throw s.error;
    await p.rpc("accept_safety");
  }
  const host = phones[0];
  await host.rpc("create_party");
  const code = (await host.rpc("party_state")).data.code;
  for (const p of phones.slice(1)) await p.rpc("join_party", { party_code: code });
  await host.rpc("set_area", { new_lat: LAT, new_lng: LNG, new_radius: 150 });
  for (let i = 0; i < 36; i++) await host.rpc("add_safe_point", { at_lat: LAT + (i % 6 - 2.5) * 35 / mLat, at_lng: LNG + (Math.floor(i / 6) - 2.5) * 35 / mLng });
  for (const p of phones) await p.rpc("set_ready", { is_ready: true });
  const start = await host.rpc("start_match");
  if (start.error) throw start.error;
  const m = (await host.rpc("party_state")).data.match as string;
  ok(m, "match starts");
  let pulses = 0;
  host.db.channel("m").on("postgres_changes", { event: "*", schema: "public", table: "match_pulse", filter: `match_id=eq.${m}` }, () => pulses++).subscribe();
  for (const p of phones) runs.push(p.run(m));
  await until("first answers", () => phones.every((p) => p.s), 20);
  const surv = phones.filter((p) => p.s.team === "survivor"), killer = phones.find((p) => p.s.team === "killer")!;
  ok(surv.length === 3 && killer, "three Survivors, one Killer");
  ok(phones.every((p) => p.s.phase === "prep" && (p.s.objectives ?? []).length === 0), "nothing is shown during preparation");

  // Preparation: a photo clue, then spread out.
  const path = `${m}/${surv[0].id}/${Date.now()}.jpg`, jpg = new Blob([new Uint8Array([255, 216, 255, 217])], { type: "image/jpeg" });
  await wait(4000);
  const up = await surv[0].db.storage.from("match-photos").upload(path, jpg);
  ok(!up.error, "preparation photo uploads", up.error?.message);
  const ph = await surv[0].rpc("add_photo", { m, photo_path: path });
  ok(!ph.error, "preparation photo is saved", ph);
  await until("the hunt", () => phones.every((p) => p.s.phase === "hunt"), 200);
  ok(phones.every((p) => p.kinds.has("hunt_started")), "everyone hears that the hunt began");
  ok(surv.every((p) => p.s.objectives.length === 10 && p.s.shop_at), "Survivors see 10 objectives and the shop");
  ok(killer.s.objectives.length === 3 && !("shop_at" in killer.s), "Killer sees only clue boxes and never the shop");
  ok(killer.s.photos.length === 1, "Killer sees the photo clue", killer.s.photos);
  if (killer.s.photos[0]) ok(!(await killer.db.storage.from("match-photos").download(killer.s.photos[0].path)).error, "Killer can open the photo");
  ok((await surv[0].rpc("buy_item", { m, item: "cloak" })).error, "buying away from the shop is refused");

  // The Killer sabotages, opens a clue box and uses an ability while Survivors work.
  const hunt = (async () => {
    const sb = await killer.rpc("sabotage", { m });
    ok(!sb.error, "sabotage works", sb);
    await until("sabotage news", () => surv.some((p) => p.kinds.has("sabotaged")), 15);
    if (killer.s.role.ability) ok(!(await killer.rpc("use_ability", { m })).error, `Killer ability ${killer.s.role.ability}`);
    ok(await objective(killer, killer.s.objectives[0], m) && await until("the clue", () => killer.kinds.has("clue_found"), 10), "clue box opens");
  })();

  // Three Survivors share the work: hard ones first, then normal, until the exit opens.
  const todo = [...surv[0].s.objectives].sort((a: Any, b: Any) => Number(b.hard) - Number(a.hard)), queue = [...todo.slice(0, 2), ...todo.slice(4), ...todo.slice(2, 4)];
  const open = () => surv.some((p) => p.s.extraction);
  await Promise.all(surv.map(async (p, i) => {
    while (queue.length && !open()) {
      const o = queue.shift()!;
      await objective(p, o, m);
      if (i === 0 && p.s.coins >= 100 && !p.s.shop.some((x: Any) => x.bought)) {
        await p.go(p.s.shop_at, "the shop", () => p.s.shop_at.in_range);
        const before = p.s.coins, b = await p.rpc("buy_item", { m, item: "decoy" });
        ok(!b.error, "buying at the shop works", b);
        await until("the item", () => p.s.shop.find((x: Any) => x.id === "decoy").bought, 10);
        ok(p.s.coins === before - 100, "coins are taken", [before, p.s.coins]);
        ok((await p.rpc("use_item", { m, item: "decoy" })).data?.placed, "decoy is placed");
        const trig = await p.rpc("use_item", { m, item: "decoy" });
        ok(trig.data?.used, "decoy is triggered", trig);
      }
    }
  }));
  await hunt;
  await until("the exit", open, 20);
  ok(open(), "six objectives open the extraction zone");
  ok(killer.kinds.has("extraction_active"), "Killer hears that extraction is active");
  await until("traces", () => (killer.s.traces ?? []).length > 0, 60);
  ok((killer.s.traces ?? []).length > 0, "Killer sees rough activity traces");

  // One Survivor is caught, two get away.
  const victim = surv[2];
  victim.target = victim.pos;
  await killer.go(victim.pos, "a Survivor");
  await wait(5000);
  ok(victim.near >= 2, "the Survivor was warned that danger is close", victim.near);
  const hit = await killer.rpc("tag", { m, seen: [] });
  ok(hit.data?.ok, "the tag counts", hit);
  await until("elimination", () => victim.s.status === "eliminated", 10);
  ok(victim.s.status === "eliminated" && !("objectives" in victim.s), "the caught Survivor learns nothing more");
  await Promise.all(surv.slice(0, 2).map((p) => p.go(p.s.extraction, "the exit")));
  ok(await until("both escapes", () => surv.slice(0, 2).every((p) => p.s.status === "escaped"), 60), "two Survivors escape after holding the zone");
  await until("the end", () => phones.every((p) => p.s.phase === "ended"), 20);
  const res = await Promise.all(phones.map((p) => p.rpc("match_results", { m })));
  ok(res.every((r) => r.data?.winner === "survivor"), "everyone gets results: Survivors win", res.map((r) => r.error ?? r.data?.winner));
  ok(res.every((r) => r.data?.xp > 0 && r.data?.coins > 0), "everyone earns XP and coins", res.map((r) => [r.data?.xp, r.data?.coins]));
  const prof = await surv[0].rpc("my_profile");
  ok(prof.data?.history?.length === 1 && !prof.data?.active_match, "the match is in the history and no longer active", prof.data?.active_match);
  ok(prof.data?.achievements?.some((a: Any) => a.at), "an achievement is unlocked");
  ok(phones.every((p) => p.errors.length === 0), "no position report failed", phones.map((p) => p.errors));
  ok(pulses > 5, `live updates arrived during the match (${pulses})`);
  beats.sort((a, b) => a - b);
  console.log(`INFO ${beats.length} position reports, typical ${beats[beats.length >> 1]} ms, slowest 5% over ${beats[Math.floor(beats.length * .95)]} ms`);
  console.log(`INFO puzzles solved: ${[...solvedKinds].sort().join(", ")}`);
} catch (e) {
  ok(false, "stopped", String(e));
} finally {
  for (const p of phones) p.stop = true;
  await Promise.all(runs);
  let left = 0;
  for (const p of phones) {
    await p.rpc("leave_party");
    if ((await admin.auth.admin.deleteUser(p.id)).error) left++;
  }
  ok(left === 0, "temporary players deleted");
  console.log(bad ? `${bad} FAILED` : "ALL PASSED");
  Deno.exit(bad ? 1 : 0);
}
