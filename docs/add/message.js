// What a provider's message says, however it's written: "Host: http://tv.example:8080, User: maria, Pass: 1234", or a link
// that has all of it. The same rules as in the iPhone app (ProviderText.swift). Nothing leaves the phone here.
const LINK = /https?:\/\/[^\s<>"'|,;()[\]]+/gi;
const clean = (s) => s.replace(/^[*_`"'<>]+|[*_`"'<>.]+$/g, "");

function login(link) {
  const m = link.match(/^(https?:\/\/.+?)\/(?:get|player_api|xmltv)\.php\?(.+)$/i);
  if (!m) return null;
  const q = new URLSearchParams(m[2]);
  const username = q.get("username") || "", password = q.get("password") || "";
  return username && password ? { server: m[1], username, password } : null;
}

/** A name for it, a colon or an equals sign, and the thing itself. */
function said(text, names) {
  const re = new RegExp(`(?:^|[^\\p{L}\\p{N}])(?:${names})\\s*[^\\p{L}\\p{N}\\s:=]*\\s*[:=]+[\\s*_]*([^\\s|,;]+)`, "gimu");
  for (const m of text.matchAll(re)) { const v = m[1].replace(/^[*_`"'<>]+|[*_`"'<>]+$/g, ""); if (v) return v; }
  return "";
}

/** { server, username, password }, or { link }, or null when there's neither. */
export function readMessage(text) {
  const links = (text.match(LINK) || []).map(clean);
  for (const l of links) { const x = login(l); if (x) return x; }
  const username = said(text, "user\\s*name|user|login|usr|benutzer(?:name)?|utilisateur|usuario|usuário|gebruikersnaam|όνομα χρήστη|χρήστης");
  const password = said(text, "pass\\s*word|pass|pwd|pw|passwort|mot de passe|contraseña|clave|senha|wachtwoord|κωδικός");
  const host = said(text, "server\\s*(?:url|address|adres)?|host\\s*(?:name|url)?|dns|portal\\s*(?:url)?|url|address|domain|serveur|servidor|διεύθυνση");
  if (username && password) {
    const server = (host.includes(".") ? host : links[0] || "").replace(/^(https?:\/\/[^/]+)\/.*$/i, "$1");
    return server ? { server, username, password } : null;
  }
  const m3u = links.find((l) => l.toLowerCase().includes(".m3u"));
  if (m3u) return { link: m3u };
  if (links.length === 1 && text.trim() === links[0] && links[0].split("/").filter(Boolean).length > 2) return { link: links[0] };
  return null;
}
