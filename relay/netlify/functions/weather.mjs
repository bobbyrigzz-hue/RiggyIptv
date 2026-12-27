// The weather for the window on the TV's home page, from the Norwegian Meteorological Institute (api.met.no,
// NLOD / CC BY 4.0). Their terms ask apps to come through a server that says who it is and keeps answers, so
// this does both: everyone near the same town shares one answer for three hours. It is told a town's rough
// position and nothing else, and keeps no record of who asked.
const WHO = "RiggyIPTV/2.2 https://github.com/bobbyrigzz-hue/RiggyIptv";
const HOURS = 14;

const reply = (status, body, headers = {}) => new Response(body, { status, headers: { "Content-Type": "application/json", "Netlify-Vary": "query=lat|lon", ...headers } });

/** A position to one decimal (about ten kilometres), or nothing. */
export function near(v, limit) {
  if (v === null || !/^-?\d{1,3}(\.\d{1,6})?$/.test(v)) return null;
  const n = Math.round(Number(v) * 10) / 10;
  return Math.abs(n) <= limit ? n : null;
}

/** Only what the window shows: time, temperature, wind, humidity, pressure and the kind of weather. */
export function short(d) {
  const hours = [];
  for (const e of d?.properties?.timeseries ?? []) {
    const now = e.data?.instant?.details, next = e.data?.next_1_hours ?? e.data?.next_6_hours;
    const t = Date.parse(e.time) / 1000, s = next?.summary?.symbol_code;
    if (!now || !s || !Number.isFinite(t) || !Number.isFinite(now.air_temperature)) continue;
    hours.push({ t, c: now.air_temperature, w: now.wind_speed ?? 0, h: Math.round(now.relative_humidity ?? 50), p: Math.round(now.air_pressure_at_sea_level ?? 0), s });
    if (hours.length === HOURS) break;
  }
  return hours.length ? { v: 1, hours } : null;
}

export default async (req) => {
  if (req.method !== "GET") return reply(405, '{"error":"GET only"}');
  const q = new URL(req.url).searchParams, lat = near(q.get("lat"), 90), lon = near(q.get("lon"), 180);
  if (lat === null || lon === null) return reply(400, '{"error":"lat and lon, please"}');
  try {
    const r = await fetch(`https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=${lat}&lon=${lon}`, { headers: { "User-Agent": WHO }, signal: AbortSignal.timeout(8000) });
    const w = r.ok ? short(await r.json()) : null;
    if (!w) return reply(502, `{"error":"no forecast (${r.status})"}`, { "Cache-Control": "no-store" });
    return reply(200, JSON.stringify(w), {
      "Cache-Control": "public, max-age=1800",
      "Netlify-CDN-Cache-Control": "public, durable, max-age=10800, stale-while-revalidate=3600"
    });
  } catch { return reply(502, '{"error":"no answer"}', { "Cache-Control": "no-store" }); }
};

export const config = { path: "/weather", rateLimit: { windowLimit: 30, windowSize: 60, aggregateBy: ["ip", "domain"] } };
