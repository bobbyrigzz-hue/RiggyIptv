// Passes a playlist from the "Add from phone" page to the TV's address on ntfy.sh. ntfy.sh stopped taking
// messages straight from web pages on 16 December 2026 and asks for them to come through a server instead.
// Everything is already encrypted on the phone for one TV; this only ever sees, and never keeps, ciphertext.
const PAGE = "https://bobbyrigzz-hue.github.io";
const B64 = /^[A-Za-z0-9_-]+$/;

const reply = (status, text) => new Response(text, { status, headers: { "Access-Control-Allow-Origin": PAGE, "Vary": "Origin", "Cache-Control": "no-store" } });

/** Only what our own page makes: a RiggyIPTV address and an encrypted playlist, nothing else. */
export function check(text) {
  if (text.length > 6000) return null;
  let o, m;
  try { o = JSON.parse(text); m = JSON.parse(o.message); } catch { return null; }
  if (typeof o.topic !== "string" || !/^rgy[0-9a-f]{32}$/.test(o.topic) || !m || m.v !== 1) return null;
  for (const k of ["epk", "iv", "ct"]) if (typeof m[k] !== "string" || !B64.test(m[k])) return null;
  if (m.epk.length !== 87 || m.iv.length !== 16) return null;
  const body = JSON.stringify({ v: 1, epk: m.epk, iv: m.iv, ct: m.ct });
  return body.length <= 4000 ? { topic: o.topic, body } : null;
}

export default async (req) => {
  if (req.method !== "POST") return reply(405, "POST only");
  if (req.headers.get("origin") !== PAGE) return reply(403, "Not from the RiggyIPTV page");
  const m = check(await req.text());
  if (!m) return reply(400, "Not a RiggyIPTV playlist");
  try {
    const r = await fetch(`https://ntfy.sh/${m.topic}`, { method: "POST", body: m.body, signal: AbortSignal.timeout(8000) });
    return reply(r.ok ? 200 : 502, r.ok ? "sent" : `relay ${r.status}`);
  } catch { return reply(502, "relay unreachable"); }
};

export const config = { path: "/send", rateLimit: { windowLimit: 10, windowSize: 60, aggregateBy: ["ip", "domain"] } };
