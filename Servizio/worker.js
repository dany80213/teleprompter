import { DurableObject } from "cloudflare:workers";
import page from "./page.html";

// Passa testi cifrati da un browser all'iPad. La chiave sta nella parte del link
// dopo "#", che i browser non inviano mai: questo servizio non puo' leggere i testi.
const LIFE = 24 * 60 * 60 * 1000, MAX_BYTES = 10 * 1024 * 1024, MAX_PENDING = 10, CHUNK = 1024 * 1024;

const json = (body, status = 200) => Response.json(body, { status, headers: { "cache-control": "no-store" } });
const sha256 = async text => [...new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)))]
  .map(b => b.toString(16).padStart(2, "0")).join("");

/** Una casella per ogni link: vive 24 ore, poi si cancella da sola. */
export class Room extends DurableObject {
  meta() { return this.ctx.storage.get("meta"); }

  async open(hash) {
    let meta = await this.meta();
    if (meta && meta.hash !== hash) return null;
    if (!meta) {
      meta = { hash, expires: Date.now() + LIFE, pending: [], results: {} };
      await this.ctx.storage.put("meta", meta);
      await this.ctx.storage.setAlarm(meta.expires);
    }
    return meta.expires;
  }

  async exists() { return !!(await this.meta()); }

  async add(bytes) {
    const meta = await this.meta();
    if (!meta) return { error: 404 };
    if (meta.pending.length >= MAX_PENDING) return { error: 429 };
    const id = crypto.randomUUID(), entries = {};
    let chunks = 0;
    for (let at = 0; at < bytes.byteLength; at += CHUNK) entries["m:" + id + ":" + chunks++] = bytes.slice(at, at + CHUNK);
    meta.pending.push({ id, chunks });
    entries.meta = meta;
    await this.ctx.storage.put(entries);
    return { id };
  }

  async status(id) {
    const meta = await this.meta();
    if (!meta) return null;
    return meta.results[id] ?? (meta.pending.some(m => m.id === id) ? "pending" : null);
  }

  async list(hash) {
    const meta = await this.meta();
    return meta && meta.hash === hash ? meta.pending.map(m => m.id) : null;
  }

  async read(hash, id) {
    const meta = await this.meta();
    const message = meta && meta.hash === hash && meta.pending.find(m => m.id === id);
    if (!message) return null;
    const parts = [];
    for (let n = 0; n < message.chunks; n++) parts.push(await this.ctx.storage.get("m:" + id + ":" + n));
    return new Blob(parts).arrayBuffer();
  }

  async finish(hash, id, result) {
    const meta = await this.meta();
    if (!meta || meta.hash !== hash) return false;
    const message = meta.pending.find(m => m.id === id);
    if (!message) return true;
    meta.pending = meta.pending.filter(m => m.id !== id);
    meta.results[id] = result;
    for (const old of Object.keys(meta.results).slice(0, -50)) delete meta.results[old];
    await this.ctx.storage.put("meta", meta);
    await this.ctx.storage.delete(Array.from({ length: message.chunks }, (_, n) => "m:" + id + ":" + n));
    return true;
  }

  async alarm() { await this.ctx.storage.deleteAll(); }
}

export default {
  async fetch(request, env) {
    const { pathname, searchParams } = new URL(request.url), method = request.method;

    if (method === "GET" && /^\/[\w-]{22}$/.test(pathname)) {
      const nonce = crypto.randomUUID();
      return new Response(page.replaceAll("__NONCE__", nonce), { headers: {
        "content-type": "text/html; charset=utf-8",
        "cache-control": "no-store",
        "referrer-policy": "no-referrer",
        "x-robots-tag": "noindex",
        "x-content-type-options": "nosniff",
        "content-security-policy": "default-src 'none'; connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; script-src 'nonce-" + nonce + "'; style-src 'nonce-" + nonce + "'",
      } });
    }

    const route = pathname.match(/^\/api\/([\w-]{22})(\/m(?:\/([\w-]{36}))?)?$/);
    if (!route) return json({ error: "not found" }, 404);
    const [, name, messages, id] = route, room = env.ROOMS.getByName(name);

    // Chi invia: senza credenziali, puo' solo aggiungere un messaggio e sapere se e' arrivato.
    if (!messages && method === "GET") return (await room.exists()) ? json({}) : json({ error: "expired" }, 404);
    if (messages && !id && method === "POST") {
      if (Number(request.headers.get("content-length") ?? 0) > MAX_BYTES) return json({ error: "too large" }, 413);
      const body = await request.arrayBuffer();
      if (body.byteLength > MAX_BYTES) return json({ error: "too large" }, 413);
      if (body.byteLength < 29) return json({ error: "empty" }, 400);
      const added = await room.add(body);
      return added.error ? json({ error: "refused" }, added.error) : json(added);
    }
    if (id && method === "GET" && searchParams.has("status")) {
      const state = await room.status(id);
      return state ? json({ state }) : json({ error: "expired" }, 404);
    }

    // L'iPad: si identifica con il segreto scelto quando ha creato la casella.
    const secret = (request.headers.get("authorization") ?? "").replace(/^Bearer /, "");
    if (secret.length < 20) return json({ error: "unauthorized" }, 401);
    const hash = await sha256(secret);
    if (!messages && method === "PUT") {
      if ((await sha256(request.headers.get("x-app-key") ?? "")) !== (await sha256(env.APP_KEY))) return json({ error: "unauthorized" }, 401);
      const expires = await room.open(hash);
      return expires ? json({ expires }) : json({ error: "taken" }, 403);
    }
    if (messages && !id && method === "GET") {
      const ids = await room.list(hash);
      return ids ? json({ ids }) : json({ error: "expired" }, 404);
    }
    if (id && method === "GET") {
      const bytes = await room.read(hash, id);
      return bytes ? new Response(bytes, { headers: { "content-type": "application/octet-stream", "cache-control": "no-store" } }) : json({ error: "not found" }, 404);
    }
    if (id && method === "DELETE") {
      const result = searchParams.get("result") === "ok" ? "ok" : "unreadable";
      return (await room.finish(hash, id, result)) ? json({}) : json({ error: "expired" }, 404);
    }
    return json({ error: "not found" }, 404);
  },
};
