// One-time: create tables in the database given by DATABASE_URL and mark staff by e-mail.
// Usage: DATABASE_URL=... ADMIN_EMAIL=staff@gmail.com node setup-db.js
const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');
const { setup, runWith } = require('./core');
const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 1 });
runWith(pool, 'unused-for-setup', () => setup(fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8'), process.env.ADMIN_EMAIL))
  .then(() => { console.log('Database ready'); return pool.end(); })
  .catch((e) => { console.error('Setup failed:', e.message); process.exit(1); });
