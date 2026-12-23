import { overpassQuery, samplePoints, type Way } from "../_shared/points.ts";

const area = { lat: 45, lng: 25, radius: 100 };
const m = (north: number, east: number) => ({ lat: 45 + north / 111320, lon: 25 + east / (111320 * Math.cos(Math.PI / 4)) });
const path = (tags: Record<string, string>): Way => ({ tags, geometry: [m(0, -60), m(0, 0), m(0, 60)] });
const assert = (c: boolean, msg: string) => {
  if (!c) throw new Error(msg);
};

Deno.test("samples along a public path, away from its ends", () => {
  const p = samplePoints([path({ highway: "footway" })], area);
  assert(p.length === 18, `got ${p.length}`);
  assert(p.every(([, lng]) => Math.abs((lng - 25) * 111320 * Math.cos(Math.PI / 4)) <= 52.1), "too close to an end");
});
Deno.test("skips private, crossing, tunnel, bridge and climbing paths", () => {
  const bad: Record<string, string>[] = [
    { access: "private" }, { foot: "no" }, { footway: "crossing" }, { tunnel: "yes" }, { bridge: "yes" }, { sac_scale: "alpine_hiking" },
  ];
  for (const t of bad) assert(samplePoints([path(t)], area).length === 0, JSON.stringify(t));
});
Deno.test("drops points outside the area", () => {
  assert(samplePoints([{ tags: {}, geometry: [m(0, 200), m(0, 400)] }], area).length === 0, "outside");
});
Deno.test("never asks for roads", () => assert(!/primary|residential|service/.test(overpassQuery(area)), "roads"));
