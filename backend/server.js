// Blood Bank API – Node.js server (local development / any VPS)
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');
const { handle, setup, runWith, CORS } = require('./core');

loadEnv(path.join(__dirname, '.env'));
const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || '127.0.0.1';
const JWT_SECRET = process.env.JWT_SECRET;
if (!JWT_SECRET || JWT_SECRET.length < 32) { console.error('Set JWT_SECRET (32+ chars) in .env'); process.exit(1); }
const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 10 });

// optional, for push notifications
function readFcmFile() {
  const f = path.join(__dirname, 'fcm-service-account.json');
  return fs.existsSync(f) ? fs.readFileSync(f, 'utf8') : null;
}

function loadEnv(file) {
  if (!fs.existsSync(file)) return;
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    const m = line.match(/^\s*([A-Z0-9_]+)\s*=\s*(.*)\s*$/);
    if (m && process.env[m[1]] === undefined) process.env[m[1]] = m[2].replace(/^['"]|['"]$/g, '');
  }
}

const server = http.createServer((r, res) => {
  let bodyText = '';
  r.on('data', (c) => { bodyText += c; if (bodyText.length > 1e6) r.destroy(); });
  r.on('end', () => runWith(pool, JWT_SECRET, async () => {
    const out = await handle({
      method: r.method,
      url: r.url,
      authorization: r.headers.authorization,
      bodyText,
      ip: r.headers['x-forwarded-for']?.split(',')[0].trim() || r.socket.remoteAddress,
    });
    res.writeHead(out.status, { 'Content-Type': 'application/json; charset=utf-8', ...CORS });
    res.end(out.json === null ? undefined : JSON.stringify(out.json));
  }, { fcm: process.env.FCM_SERVICE_ACCOUNT || readFcmFile() }));
});

runWith(pool, JWT_SECRET, () => setup(fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8'),
  { phone: process.env.ADMIN_PHONE, password: process.env.ADMIN_PASSWORD, name: process.env.ADMIN_NAME }))
  .then(() => server.listen(PORT, HOST, () => console.log(`Blood Bank API on http://${HOST}:${PORT}`)))
  .catch((e) => { console.error('Startup failed:', e.message); process.exit(1); });
