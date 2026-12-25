// RiggyIPTV "Add from phone": encrypts a playlist for one TV and sends it through the relay.
// Scheme: ECDH P-256 (ephemeral key) + HKDF-SHA256 (32 zero-byte salt, info "riggyiptv-pairing-v1") + AES-256-GCM.
// The TV's public key and relay topic come from the URL fragment, which is never sent to any server.

// Our own small server (relay/ in this repository) hands the encrypted message to ntfy.sh, where the TV reads it.
export const RELAY = "https://riggyiptv-relay.netlify.app/send";
const INFO = new TextEncoder().encode("riggyiptv-pairing-v1");

export function b64urlEncode(bytes) {
  let s = "";
  for (const b of new Uint8Array(bytes)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function b64urlDecode(text) {
  const s = text.replace(/-/g, "+").replace(/_/g, "/");
  const bin = atob(s + "===".slice((s.length + 3) % 4));
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

export function parseFragment(hash) {
  const p = new URLSearchParams(hash.replace(/^#/, ""));
  const topic = p.get("t") || "", key = p.get("k") || "", code = p.get("d") || "";
  if (!/^rgy[0-9a-f]{32}$/.test(topic) || key.length < 80) return null;
  return { topic, key, code };
}

export async function encryptPlaylist(tvKeyB64, playlist, subtle = globalThis.crypto.subtle, rnd = globalThis.crypto) {
  const tvKey = await subtle.importKey("raw", b64urlDecode(tvKeyB64), { name: "ECDH", namedCurve: "P-256" }, false, []);
  const eph = await subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const shared = await subtle.deriveBits({ name: "ECDH", public: tvKey }, eph.privateKey, 256);
  const hkdfKey = await subtle.importKey("raw", shared, "HKDF", false, ["deriveKey"]);
  const aes = await subtle.deriveKey(
    { name: "HKDF", hash: "SHA-256", salt: new Uint8Array(32), info: INFO },
    hkdfKey, { name: "AES-GCM", length: 256 }, false, ["encrypt"]);
  const iv = rnd.getRandomValues(new Uint8Array(12));
  const ct = await subtle.encrypt({ name: "AES-GCM", iv }, aes, new TextEncoder().encode(JSON.stringify(playlist)));
  const epk = await subtle.exportKey("raw", eph.publicKey);
  return JSON.stringify({ v: 1, epk: b64urlEncode(epk), iv: b64urlEncode(iv), ct: b64urlEncode(ct) });
}

export async function sendPlaylist(topic, tvKeyB64, playlist) {
  const message = await encryptPlaylist(tvKeyB64, playlist);
  if (message.length > 4000) throw new Error("That link is too long to send. Please shorten it, or type it on the TV.");
  let res;
  try {
    res = await fetch(RELAY, { method: "POST", body: JSON.stringify({ topic, message }) });
  } catch (_) {
    throw new Error("Couldn't send. Check this phone's internet connection and try again.");
  }
  if (res.status === 429) throw new Error("Too many tries. Please wait a minute and try again.");
  if (!res.ok) throw new Error(`Couldn't send (${res.status}). Please try again in a minute.`);
}
