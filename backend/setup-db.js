// One-time: create tables + staff account in the database given by DATABASE_URL.
// Usage: DATABASE_URL=... ADMIN_PHONE=... ADMIN_PASSWORD=... node setup-db.js
const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');
const { setup, runWith } = require('./core');
const pool = new Pool({ connectionString: process.env.DATABASE_URL, max: 1 });
runWith(pool, 'unused-for-setup', () => setup(fs.readFileSync(path.join(__dirname, 'schema.sql'), 'utf8'),
  { phone: process.env.ADMIN_PHONE, password: process.env.ADMIN_PASSWORD, name: process.env.ADMIN_NAME }))
  .then(() => { console.log('Database ready'); return pool.end(); })
  .catch((e) => { console.error('Setup failed:', e.message); process.exit(1); });
