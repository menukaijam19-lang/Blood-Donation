// Blood Bank API – Cloudflare Worker entry (PostgreSQL on Neon)
import { Pool } from 'pg';
import core from './core.js';

const { handle, runWith, CORS } = core;

export default {
  async fetch(request, env, ctx) {
    // One small pool per request; closed after the response is sent
    const pool = new Pool({ connectionString: env.DATABASE_URL, max: 1 });
    try {
      const out = await runWith(pool, env.JWT_SECRET, async () => handle({
        method: request.method,
        url: request.url,
        authorization: request.headers.get('Authorization'),
        bodyText: ['POST', 'PUT', 'PATCH'].includes(request.method) ? await request.text() : '',
        ip: request.headers.get('CF-Connecting-IP') || '',
      }));
      return new Response(out.json === null ? null : JSON.stringify(out.json), {
        status: out.status,
        headers: { 'Content-Type': 'application/json; charset=utf-8', ...CORS },
      });
    } finally {
      ctx.waitUntil(pool.end().catch(() => {}));
    }
  },
};
