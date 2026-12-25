import { DurableObject } from "cloudflare:workers";

// Maps a 9-digit LiteDesk code to the host's Cloudflare quick tunnel. Each
// code is its own Durable Object, so a lookup always sees the latest claim.

const CODE = /^[1-9][0-9]{8}$/;
const TUNNEL = /^[a-z0-9]+(?:-[a-z0-9]+)*\.trycloudflare\.com$/;
const TOKEN = /^[A-Za-z0-9_-]{32,128}$/;

const TTL_MS = 10 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
// Wrong guesses are what brute forcing produces; successful lookups and
// renewals of a code the host already holds are not limited.
const MISS_LIMIT = 20;
const CLAIM_LIMIT = 60;

export class CodeSlot extends DurableObject {
  async isOwnedBy(token) {
    const entry = await this.live();
    return entry !== null && entry.token === token;
  }

  async claim(tunnel, token) {
    const entry = await this.live();
    if (entry && entry.token !== token) return false;
    const expiresAt = Date.now() + TTL_MS;
    await this.ctx.storage.put("entry", { tunnel, token, expiresAt });
    await this.ctx.storage.setAlarm(expiresAt);
    return true;
  }

  async release(token) {
    const entry = await this.live();
    if (entry && entry.token === token) await this.ctx.storage.deleteAll();
  }

  async resolve() {
    const entry = await this.live();
    return entry ? entry.tunnel : null;
  }

  async alarm() {
    const entry = await this.ctx.storage.get("entry");
    if (entry && entry.expiresAt > Date.now()) {
      await this.ctx.storage.setAlarm(entry.expiresAt);
    } else {
      await this.ctx.storage.deleteAll();
    }
  }

  async live() {
    const entry = await this.ctx.storage.get("entry");
    return entry && entry.expiresAt > Date.now() ? entry : null;
  }
}

export class RateLimiter extends DurableObject {
  async allows(bucket, max) {
    const state = await this.current(bucket);
    return state.count < max;
  }

  async take(bucket, max) {
    const state = await this.current(bucket);
    if (state.count >= max) return false;
    state.count += 1;
    await this.ctx.storage.put(bucket, state);
    if ((await this.ctx.storage.getAlarm()) === null) {
      await this.ctx.storage.setAlarm(state.resetAt);
    }
    return true;
  }

  async alarm() {
    await this.ctx.storage.deleteAll();
  }

  async current(bucket) {
    const state = await this.ctx.storage.get(bucket);
    if (state && state.resetAt > Date.now()) return state;
    return { count: 0, resetAt: Date.now() + HOUR_MS };
  }
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

function bearer(request) {
  const header = request.headers.get("authorization") || "";
  return header.startsWith("Bearer ") ? header.slice(7) : "";
}

export default {
  async fetch(request, env) {
    const match = new URL(request.url).pathname.match(/^\/v1\/codes\/([^/]+)$/);
    if (!match) return json({ error: "not_found" }, 404);
    const code = match[1];
    if (!CODE.test(code)) return json({ error: "bad_code" }, 400);

    const ip = request.headers.get("cf-connecting-ip") || "unknown";
    const limiter = env.LIMITS.get(env.LIMITS.idFromName(ip));
    const slot = env.CODES.get(env.CODES.idFromName(code));

    switch (request.method) {
      case "GET": {
        if (!(await limiter.allows("miss", MISS_LIMIT))) return json({ error: "rate_limited" }, 429);
        const tunnel = await slot.resolve();
        if (tunnel) return json({ tunnel });
        await limiter.take("miss", MISS_LIMIT);
        return json({ error: "not_found" }, 404);
      }
      case "PUT": {
        const body = await request.json().catch(() => null);
        const tunnel = body && typeof body.tunnel === "string" ? body.tunnel.toLowerCase() : "";
        const token = body && typeof body.token === "string" ? body.token : "";
        if (!TUNNEL.test(tunnel) || !TOKEN.test(token)) return json({ error: "bad_request" }, 400);
        if (!(await slot.isOwnedBy(token)) && !(await limiter.take("claim", CLAIM_LIMIT))) {
          return json({ error: "rate_limited" }, 429);
        }
        if (!(await slot.claim(tunnel, token))) return json({ error: "taken" }, 409);
        return json({ ttl: TTL_MS / 1000 });
      }
      case "DELETE": {
        const token = bearer(request);
        if (TOKEN.test(token)) await slot.release(token);
        return new Response(null, { status: 204 });
      }
      default:
        return json({ error: "method_not_allowed" }, 405);
    }
  },
};
