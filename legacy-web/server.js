// Blood Bank – zero-dependency Node server (Node 22.5+ with built-in SQLite)
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const PORT = process.env.PORT || 3000;
const DB_PATH = path.join(__dirname, 'data', 'bloodbank.db');
const PUBLIC = path.join(__dirname, 'public');

fs.mkdirSync(path.dirname(DB_PATH), { recursive: true });
const db = new DatabaseSync(DB_PATH);
db.exec('PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL;');

// ---------- Schema ----------
db.exec(`
CREATE TABLE IF NOT EXISTS donors (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  full_name TEXT NOT NULL,
  phone TEXT NOT NULL UNIQUE,
  email TEXT,
  blood_group TEXT NOT NULL,
  gender TEXT NOT NULL,
  dob TEXT NOT NULL,
  weight_kg REAL NOT NULL,
  district TEXT NOT NULL,
  address TEXT,
  last_donation TEXT,
  medical_notes TEXT,
  emergency_contact TEXT,
  available INTEGER NOT NULL DEFAULT 1,
  consent INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE IF NOT EXISTS requests (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  patient_name TEXT NOT NULL,
  blood_group TEXT NOT NULL,
  units INTEGER NOT NULL,
  component TEXT NOT NULL DEFAULT 'Whole blood',
  hospital TEXT NOT NULL,
  district TEXT NOT NULL,
  contact_name TEXT NOT NULL,
  contact_phone TEXT NOT NULL,
  urgency TEXT NOT NULL DEFAULT 'Normal',
  needed_by TEXT,
  reason TEXT,
  status TEXT NOT NULL DEFAULT 'Open',
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE IF NOT EXISTS donations (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  donor_id INTEGER NOT NULL REFERENCES donors(id) ON DELETE CASCADE,
  request_id INTEGER REFERENCES requests(id) ON DELETE SET NULL,
  donated_on TEXT NOT NULL,
  units INTEGER NOT NULL DEFAULT 1,
  location TEXT,
  hemoglobin REAL,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);
CREATE TABLE IF NOT EXISTS stock (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  blood_group TEXT NOT NULL,
  units INTEGER NOT NULL,
  collected_on TEXT NOT NULL,
  expires_on TEXT NOT NULL,
  source TEXT,
  donation_id INTEGER REFERENCES donations(id) ON DELETE SET NULL
);
`);

// ---------- Domain rules ----------
const GROUPS = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
// Which donor groups a recipient can receive red cells from
const COMPATIBLE = {
  'O-': ['O-'],
  'O+': ['O+', 'O-'],
  'A-': ['A-', 'O-'],
  'A+': ['A+', 'A-', 'O+', 'O-'],
  'B-': ['B-', 'O-'],
  'B+': ['B+', 'B-', 'O+', 'O-'],
  'AB-': ['AB-', 'A-', 'B-', 'O-'],
  'AB+': GROUPS,
};
const MIN_AGE = 18, MAX_AGE = 65, MIN_WEIGHT = 45;
const GAP_DAYS = { Male: 90, Female: 120, Other: 120 }; // whole-blood interval
const SHELF_LIFE_DAYS = 35; // whole blood (CPDA-1)

const today = () => new Date().toISOString().slice(0, 10);
const addDays = (iso, n) => {
  const d = new Date(iso + 'T00:00:00Z');
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};
const ageOf = (dob) => {
  const b = new Date(dob), n = new Date();
  let a = n.getFullYear() - b.getFullYear();
  if (n.getMonth() < b.getMonth() || (n.getMonth() === b.getMonth() && n.getDate() < b.getDate())) a--;
  return a;
};

function eligibility(d) {
  const age = ageOf(d.dob);
  const reasons = [];
  if (age < MIN_AGE) reasons.push(`Under ${MIN_AGE}`);
  if (age > MAX_AGE) reasons.push(`Over ${MAX_AGE}`);
  if (d.weight_kg < MIN_WEIGHT) reasons.push(`Weight under ${MIN_WEIGHT} kg`);
  let next_eligible = null;
  if (d.last_donation) {
    next_eligible = addDays(d.last_donation, GAP_DAYS[d.gender] || 120);
    if (next_eligible > today()) reasons.push(`Next donation from ${next_eligible}`);
  }
  if (!d.available) reasons.push('Marked unavailable');
  return { age, eligible: reasons.length === 0, reasons, next_eligible };
}
const withElig = (d) => ({ ...d, available: !!d.available, ...eligibility(d) });

// ---------- Validation ----------
const PHONE_RE = /^\+?[0-9][0-9\s-]{6,16}$/;
function req(body, fields) {
  for (const f of fields) {
    if (body[f] === undefined || body[f] === null || String(body[f]).trim() === '')
      throw httpErr(400, `"${f.replace(/_/g, ' ')}" is required`);
  }
}
function httpErr(status, message) { const e = new Error(message); e.status = status; return e; }
function validateDonor(b) {
  req(b, ['full_name', 'phone', 'blood_group', 'gender', 'dob', 'weight_kg', 'district']);
  if (!GROUPS.includes(b.blood_group)) throw httpErr(400, 'Choose a valid blood group');
  if (!PHONE_RE.test(String(b.phone).trim())) throw httpErr(400, 'Phone number looks wrong – use digits, e.g. 98XXXXXXXX');
  if (!['Male', 'Female', 'Other'].includes(b.gender)) throw httpErr(400, 'Choose a gender');
  if (isNaN(Date.parse(b.dob))) throw httpErr(400, 'Date of birth is not a valid date');
  if (ageOf(b.dob) < 16) throw httpErr(400, 'Donors must be at least 18 years old');
  const w = Number(b.weight_kg);
  if (!(w > 20 && w < 250)) throw httpErr(400, 'Weight should be in kg, e.g. 60');
  if (b.last_donation && b.last_donation > today()) throw httpErr(400, 'Last donation date cannot be in the future');
}
function validateRequest(b) {
  req(b, ['patient_name', 'blood_group', 'units', 'hospital', 'district', 'contact_name', 'contact_phone']);
  if (!GROUPS.includes(b.blood_group)) throw httpErr(400, 'Choose a valid blood group');
  if (!PHONE_RE.test(String(b.contact_phone).trim())) throw httpErr(400, 'Contact phone looks wrong');
  const u = Number(b.units);
  if (!(Number.isInteger(u) && u >= 1 && u <= 20)) throw httpErr(400, 'Units must be between 1 and 20');
  if (!['Normal', 'Urgent', 'Critical'].includes(b.urgency || 'Normal')) throw httpErr(400, 'Invalid urgency');
}
const clean = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : String(v).trim());

// ---------- Queries ----------
function listDonors(q) {
  let sql = 'SELECT * FROM donors WHERE 1=1';
  const args = [];
  if (q.group) {
    const groups = q.compatible === '1' ? COMPATIBLE[q.group] || [] : [q.group];
    sql += ` AND blood_group IN (${groups.map(() => '?').join(',')})`;
    args.push(...groups);
  }
  if (q.district) { sql += ' AND district LIKE ?'; args.push(`%${q.district}%`); }
  if (q.search) {
    sql += ' AND (full_name LIKE ? OR phone LIKE ? OR email LIKE ? OR address LIKE ?)';
    args.push(...Array(4).fill(`%${q.search}%`));
  }
  sql += ' ORDER BY full_name COLLATE NOCASE';
  let rows = db.prepare(sql).all(...args).map(withElig);
  if (q.eligible === '1') rows = rows.filter((d) => d.eligible);
  return rows;
}

function stockSummary() {
  const rows = db.prepare(
    'SELECT blood_group, SUM(units) AS units, MIN(expires_on) AS next_expiry FROM stock WHERE units > 0 AND expires_on >= ? GROUP BY blood_group'
  ).all(today());
  const map = Object.fromEntries(GROUPS.map((g) => [g, { blood_group: g, units: 0, next_expiry: null }]));
  for (const r of rows) map[r.blood_group] = r;
  return GROUPS.map((g) => map[g]);
}

function takeFromStock(groups, units) {
  // FIFO: issue the units that expire first, preferring exact group order given
  let left = units;
  const issued = [];
  for (const g of groups) {
    const lots = db.prepare(
      'SELECT * FROM stock WHERE blood_group = ? AND units > 0 AND expires_on >= ? ORDER BY expires_on'
    ).all(g, today());
    for (const lot of lots) {
      if (!left) break;
      const n = Math.min(lot.units, left);
      db.prepare('UPDATE stock SET units = units - ? WHERE id = ?').run(n, lot.id);
      issued.push({ blood_group: g, units: n });
      left -= n;
    }
    if (!left) break;
  }
  return { issued, short: left };
}

// ---------- Sample data (only for an empty database) ----------
function seed() {
  if (db.prepare('SELECT COUNT(*) c FROM donors').get().c > 0) return;
  const donors = [
    ['Aarav Shrestha', '9841000001', 'aarav@example.com', 'O+', 'Male', '1995-04-12', 68, 'Kathmandu', 'Baneshwor', addDays(today(), -200), '', '9841000101'],
    ['Sita Gurung', '9841000002', '', 'A+', 'Female', '1998-09-02', 54, 'Lalitpur', 'Jawalakhel', addDays(today(), -60), '', ''],
    ['Ramesh Karki', '9841000003', 'ramesh@example.com', 'B+', 'Male', '1989-01-20', 75, 'Bhaktapur', 'Suryabinayak', null, '', '9841000103'],
    ['Pooja Tamang', '9841000004', '', 'O-', 'Female', '2000-11-15', 50, 'Kathmandu', 'Chabahil', addDays(today(), -150), '', ''],
    ['Bikash Thapa', '9841000005', '', 'AB+', 'Male', '1992-06-30', 80, 'Pokhara', 'Lakeside', addDays(today(), -30), 'Mild asthma (controlled)', ''],
    ['Anita Rai', '9841000006', 'anita@example.com', 'A-', 'Female', '1996-03-08', 58, 'Kathmandu', 'Kalanki', null, '', ''],
    ['Suman Magar', '9841000007', '', 'B-', 'Male', '1987-12-25', 72, 'Chitwan', 'Bharatpur', addDays(today(), -400), '', ''],
    ['Nisha Maharjan', '9841000008', '', 'O+', 'Female', '2001-07-19', 47, 'Lalitpur', 'Patan', null, '', ''],
  ];
  const ins = db.prepare(`INSERT INTO donors (full_name, phone, email, blood_group, gender, dob, weight_kg, district, address, last_donation, medical_notes, emergency_contact)
    VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`);
  for (const d of donors) ins.run(...d.map((v) => (v === '' ? null : v)));
  const st = db.prepare('INSERT INTO stock (blood_group, units, collected_on, expires_on, source) VALUES (?,?,?,?,?)');
  [['O+', 6, -10], ['A+', 4, -5], ['B+', 3, -20], ['O-', 1, -3], ['AB+', 2, -12], ['A-', 1, -30]].forEach(([g, u, off]) => {
    const c = addDays(today(), off);
    st.run(g, u, c, addDays(c, SHELF_LIFE_DAYS), 'Opening stock');
  });
  db.prepare(`INSERT INTO requests (patient_name, blood_group, units, component, hospital, district, contact_name, contact_phone, urgency, needed_by, reason)
    VALUES (?,?,?,?,?,?,?,?,?,?,?)`).run('Hari Bahadur', 'B+', 2, 'Whole blood', 'Bir Hospital', 'Kathmandu', 'Gita Bahadur', '9851000010', 'Urgent', addDays(today(), 1), 'Surgery');
  console.log('Seeded sample data (delete data/bloodbank.db to start empty).');
}
seed();

// ---------- HTTP helpers ----------
function send(res, status, data) {
  const body = JSON.stringify(data);
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
  res.end(body);
}
function readBody(r) {
  return new Promise((resolve, reject) => {
    let raw = '';
    r.on('data', (c) => { raw += c; if (raw.length > 1e6) r.destroy(); });
    r.on('end', () => { try { resolve(raw ? JSON.parse(raw) : {}); } catch { reject(httpErr(400, 'Invalid JSON')); } });
    r.on('error', reject);
  });
}
const MIME = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.svg': 'image/svg+xml', '.ico': 'image/x-icon' };
function serveStatic(res, urlPath) {
  const file = path.normalize(path.join(PUBLIC, urlPath === '/' ? 'index.html' : urlPath));
  if (!file.startsWith(PUBLIC)) return send(res, 403, { error: 'Forbidden' });
  fs.readFile(file, (err, data) => {
    if (err) {
      return fs.readFile(path.join(PUBLIC, 'index.html'), (e2, html) => {
        res.writeHead(200, { 'Content-Type': MIME['.html'] }); res.end(html);
      });
    }
    res.writeHead(200, { 'Content-Type': MIME[path.extname(file)] || 'application/octet-stream' });
    res.end(data);
  });
}
function toCsv(rows, cols) {
  const esc = (v) => { const s = v == null ? '' : String(v); return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s; };
  return [cols.join(','), ...rows.map((r) => cols.map((c) => esc(r[c])).join(','))].join('\n');
}

// ---------- Routes ----------
const routes = [];
const route = (method, pattern, handler) => {
  const keys = [];
  const re = new RegExp('^' + pattern.replace(/:(\w+)/g, (_, k) => { keys.push(k); return '(\\d+)'; }) + '$');
  routes.push({ method, re, keys, handler });
};

route('GET', '/api/meta', () => ({ groups: GROUPS, compatible: COMPATIBLE, rules: { MIN_AGE, MAX_AGE, MIN_WEIGHT, GAP_DAYS, SHELF_LIFE_DAYS } }));

route('GET', '/api/stats', () => {
  const donors = db.prepare('SELECT * FROM donors').all().map(withElig);
  return {
    donors: donors.length,
    eligible: donors.filter((d) => d.eligible).length,
    open_requests: db.prepare("SELECT COUNT(*) c FROM requests WHERE status IN ('Open','Partially fulfilled')").get().c,
    critical: db.prepare("SELECT COUNT(*) c FROM requests WHERE status IN ('Open','Partially fulfilled') AND urgency='Critical'").get().c,
    donations: db.prepare('SELECT COALESCE(SUM(units),0) c FROM donations').get().c,
    expiring_soon: db.prepare('SELECT COALESCE(SUM(units),0) c FROM stock WHERE units>0 AND expires_on BETWEEN ? AND ?').get(today(), addDays(today(), 7)).c,
    stock: stockSummary(),
    by_group: GROUPS.map((g) => ({ blood_group: g, donors: donors.filter((d) => d.blood_group === g).length, eligible: donors.filter((d) => d.blood_group === g && d.eligible).length })),
  };
});

// Donors
route('GET', '/api/donors', ({ query }) => listDonors(query));
route('GET', '/api/donors.csv', ({ query, res }) => {
  const rows = listDonors(query);
  const cols = ['id', 'full_name', 'phone', 'email', 'blood_group', 'gender', 'dob', 'age', 'weight_kg', 'district', 'address', 'last_donation', 'next_eligible', 'eligible', 'available', 'medical_notes', 'emergency_contact', 'created_at'];
  res.writeHead(200, { 'Content-Type': 'text/csv; charset=utf-8', 'Content-Disposition': `attachment; filename="donors-${today()}.csv"` });
  res.end(toCsv(rows, cols));
  return undefined;
});
route('GET', '/api/donors/:id', ({ params }) => {
  const d = db.prepare('SELECT * FROM donors WHERE id=?').get(params.id);
  if (!d) throw httpErr(404, 'Donor not found');
  const history = db.prepare('SELECT * FROM donations WHERE donor_id=? ORDER BY donated_on DESC').all(params.id);
  return { ...withElig(d), history };
});
route('POST', '/api/donors', ({ body }) => {
  validateDonor(body);
  if (!body.consent) throw httpErr(400, 'Donor must agree to be contacted');
  try {
    const r = db.prepare(`INSERT INTO donors (full_name, phone, email, blood_group, gender, dob, weight_kg, district, address, last_donation, medical_notes, emergency_contact, available, consent)
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,1)`).run(
      clean(body.full_name), clean(body.phone), clean(body.email), body.blood_group, body.gender, body.dob, Number(body.weight_kg),
      clean(body.district), clean(body.address), clean(body.last_donation), clean(body.medical_notes), clean(body.emergency_contact), body.available === false ? 0 : 1);
    return withElig(db.prepare('SELECT * FROM donors WHERE id=?').get(r.lastInsertRowid));
  } catch (e) {
    if (String(e.message).includes('UNIQUE')) throw httpErr(409, 'A donor with this phone number is already registered');
    throw e;
  }
});
route('PUT', '/api/donors/:id', ({ params, body }) => {
  validateDonor(body);
  try {
    const r = db.prepare(`UPDATE donors SET full_name=?, phone=?, email=?, blood_group=?, gender=?, dob=?, weight_kg=?, district=?, address=?, last_donation=?, medical_notes=?, emergency_contact=?, available=? WHERE id=?`).run(
      clean(body.full_name), clean(body.phone), clean(body.email), body.blood_group, body.gender, body.dob, Number(body.weight_kg),
      clean(body.district), clean(body.address), clean(body.last_donation), clean(body.medical_notes), clean(body.emergency_contact), body.available ? 1 : 0, params.id);
    if (!r.changes) throw httpErr(404, 'Donor not found');
  } catch (e) {
    if (String(e.message).includes('UNIQUE')) throw httpErr(409, 'Another donor already uses this phone number');
    throw e;
  }
  return withElig(db.prepare('SELECT * FROM donors WHERE id=?').get(params.id));
});
route('PATCH', '/api/donors/:id/availability', ({ params, body }) => {
  db.prepare('UPDATE donors SET available=? WHERE id=?').run(body.available ? 1 : 0, params.id);
  return withElig(db.prepare('SELECT * FROM donors WHERE id=?').get(params.id));
});
route('DELETE', '/api/donors/:id', ({ params }) => {
  const r = db.prepare('DELETE FROM donors WHERE id=?').run(params.id);
  if (!r.changes) throw httpErr(404, 'Donor not found');
  return { ok: true };
});

// Record a donation: logs it, updates the donor, adds stock (or fulfils a request directly)
route('POST', '/api/donations', ({ body }) => {
  req(body, ['donor_id']);
  const d = db.prepare('SELECT * FROM donors WHERE id=?').get(body.donor_id);
  if (!d) throw httpErr(404, 'Donor not found');
  const el = eligibility({ ...d, available: 1 });
  if (!el.eligible && !body.override) throw httpErr(422, `Donor is not eligible: ${el.reasons.join(', ')}`);
  const on = clean(body.donated_on) || today();
  const units = 1;
  db.exec('BEGIN');
  try {
    const r = db.prepare('INSERT INTO donations (donor_id, request_id, donated_on, units, location, hemoglobin) VALUES (?,?,?,?,?,?)')
      .run(d.id, body.request_id || null, on, units, clean(body.location), body.hemoglobin ? Number(body.hemoglobin) : null);
    db.prepare('UPDATE donors SET last_donation=? WHERE id=?').run(on, d.id);
    if (body.request_id) {
      const rq = db.prepare('SELECT * FROM requests WHERE id=?').get(body.request_id);
      if (!rq) throw httpErr(404, 'Request not found');
      if (!COMPATIBLE[rq.blood_group].includes(d.blood_group)) throw httpErr(422, `${d.blood_group} is not compatible with ${rq.blood_group}`);
      updateRequestProgress(rq.id);
    } else {
      db.prepare('INSERT INTO stock (blood_group, units, collected_on, expires_on, source, donation_id) VALUES (?,?,?,?,?,?)')
        .run(d.blood_group, units, on, addDays(on, SHELF_LIFE_DAYS), `Donation by ${d.full_name}`, r.lastInsertRowid);
    }
    db.exec('COMMIT');
  } catch (e) { db.exec('ROLLBACK'); throw e; }
  return { ok: true };
});

function receivedFor(requestId) {
  const donated = db.prepare('SELECT COALESCE(SUM(units),0) c FROM donations WHERE request_id=?').get(requestId).c;
  const issued = db.prepare("SELECT COALESCE(SUM(-units),0) c FROM stock WHERE source = ?").get(`Issued to request #${requestId}`).c;
  return donated + issued;
}
function updateRequestProgress(id) {
  const rq = db.prepare('SELECT * FROM requests WHERE id=?').get(id);
  const got = receivedFor(id);
  const status = got >= rq.units ? 'Fulfilled' : got > 0 ? 'Partially fulfilled' : rq.status;
  db.prepare('UPDATE requests SET status=? WHERE id=?').run(status, id);
}

// Requests
const URG = "CASE urgency WHEN 'Critical' THEN 0 WHEN 'Urgent' THEN 1 ELSE 2 END";
route('GET', '/api/requests', ({ query }) => {
  let sql = 'SELECT * FROM requests WHERE 1=1';
  const args = [];
  if (query.status === 'active') sql += " AND status IN ('Open','Partially fulfilled')";
  else if (query.status) { sql += ' AND status=?'; args.push(query.status); }
  if (query.group) { sql += ' AND blood_group=?'; args.push(query.group); }
  sql += ` ORDER BY CASE WHEN status IN ('Open','Partially fulfilled') THEN 0 ELSE 1 END, ${URG}, created_at DESC`;
  const stock = Object.fromEntries(stockSummary().map((s) => [s.blood_group, s.units]));
  return db.prepare(sql).all(...args).map((r) => ({
    ...r,
    received: receivedFor(r.id),
    in_stock: COMPATIBLE[r.blood_group].reduce((s, g) => s + (stock[g] || 0), 0),
    matching_donors: listDonors({ group: r.blood_group, compatible: '1', eligible: '1' }).length,
  }));
});
route('POST', '/api/requests', ({ body }) => {
  validateRequest(body);
  const r = db.prepare(`INSERT INTO requests (patient_name, blood_group, units, component, hospital, district, contact_name, contact_phone, urgency, needed_by, reason)
    VALUES (?,?,?,?,?,?,?,?,?,?,?)`).run(
    clean(body.patient_name), body.blood_group, Number(body.units), clean(body.component) || 'Whole blood', clean(body.hospital), clean(body.district),
    clean(body.contact_name), clean(body.contact_phone), body.urgency || 'Normal', clean(body.needed_by), clean(body.reason));
  return db.prepare('SELECT * FROM requests WHERE id=?').get(r.lastInsertRowid);
});
route('GET', '/api/requests/:id/matches', ({ params }) => {
  const rq = db.prepare('SELECT * FROM requests WHERE id=?').get(params.id);
  if (!rq) throw httpErr(404, 'Request not found');
  const donors = listDonors({ group: rq.blood_group, compatible: '1' })
    .sort((a, b) => (b.eligible - a.eligible)
      || ((a.blood_group === rq.blood_group ? 0 : 1) - (b.blood_group === rq.blood_group ? 0 : 1))
      || ((a.district.toLowerCase() === rq.district.toLowerCase() ? 0 : 1) - (b.district.toLowerCase() === rq.district.toLowerCase() ? 0 : 1)));
  return { request: { ...rq, received: receivedFor(rq.id) }, donors, compatible_groups: COMPATIBLE[rq.blood_group] };
});
route('POST', '/api/requests/:id/issue', ({ params, body }) => {
  const rq = db.prepare('SELECT * FROM requests WHERE id=?').get(params.id);
  if (!rq) throw httpErr(404, 'Request not found');
  const remaining = rq.units - receivedFor(rq.id);
  if (remaining <= 0) throw httpErr(422, 'This request is already fulfilled');
  const want = Math.min(Number(body.units) || remaining, remaining);
  // Same group first, then other compatible groups (O- last – save universal donors)
  const order = [rq.blood_group, ...COMPATIBLE[rq.blood_group].filter((g) => g !== rq.blood_group && g !== 'O-'), ...(rq.blood_group !== 'O-' ? ['O-'] : [])]
    .filter((g, i, a) => COMPATIBLE[rq.blood_group].includes(g) && a.indexOf(g) === i);
  db.exec('BEGIN');
  try {
    const { issued, short } = takeFromStock(order, want);
    if (!issued.length) throw httpErr(422, 'No compatible blood in stock – contact matching donors instead');
    const log = db.prepare('INSERT INTO stock (blood_group, units, collected_on, expires_on, source) VALUES (?,?,?,?,?)');
    for (const i of issued) log.run(i.blood_group, -i.units, today(), today(), `Issued to request #${rq.id}`);
    updateRequestProgress(rq.id);
    db.exec('COMMIT');
    return { issued, short };
  } catch (e) { db.exec('ROLLBACK'); throw e; }
});
route('PATCH', '/api/requests/:id/status', ({ params, body }) => {
  if (!['Open', 'Partially fulfilled', 'Fulfilled', 'Cancelled'].includes(body.status)) throw httpErr(400, 'Invalid status');
  db.prepare('UPDATE requests SET status=? WHERE id=?').run(body.status, params.id);
  return { ok: true };
});
route('DELETE', '/api/requests/:id', ({ params }) => {
  db.prepare('DELETE FROM requests WHERE id=?').run(params.id);
  return { ok: true };
});

// Stock
route('GET', '/api/stock', () => ({
  summary: stockSummary(),
  lots: db.prepare('SELECT * FROM stock WHERE units > 0 ORDER BY expires_on').all().map((l) => ({ ...l, expired: l.expires_on < today() })),
}));
route('POST', '/api/stock', ({ body }) => {
  req(body, ['blood_group', 'units']);
  if (!GROUPS.includes(body.blood_group)) throw httpErr(400, 'Choose a valid blood group');
  const u = Number(body.units);
  if (!(Number.isInteger(u) && u > 0 && u <= 500)) throw httpErr(400, 'Units must be a whole number above 0');
  const c = clean(body.collected_on) || today();
  db.prepare('INSERT INTO stock (blood_group, units, collected_on, expires_on, source) VALUES (?,?,?,?,?)')
    .run(body.blood_group, u, c, clean(body.expires_on) || addDays(c, SHELF_LIFE_DAYS), clean(body.source) || 'Manual entry');
  return { ok: true };
});
route('DELETE', '/api/stock/:id', ({ params }) => {
  db.prepare('UPDATE stock SET units = 0, source = source || \' (discarded)\' WHERE id=?').run(params.id);
  return { ok: true };
});

// ---------- Server ----------
const server = http.createServer(async (r, res) => {
  const url = new URL(r.url, `http://${r.headers.host}`);
  if (!url.pathname.startsWith('/api/')) return serveStatic(res, decodeURIComponent(url.pathname));
  const match = routes.find((rt) => rt.method === r.method && rt.re.test(url.pathname));
  if (!match) return send(res, 404, { error: 'Not found' });
  try {
    const m = url.pathname.match(match.re);
    const params = Object.fromEntries(match.keys.map((k, i) => [k, Number(m[i + 1])]));
    const body = ['POST', 'PUT', 'PATCH'].includes(r.method) ? await readBody(r) : {};
    const out = match.handler({ params, body, query: Object.fromEntries(url.searchParams), res });
    if (out !== undefined) send(res, r.method === 'POST' ? 201 : 200, out);
  } catch (e) {
    if (!e.status) console.error(e);
    send(res, e.status || 500, { error: e.status ? e.message : 'Something went wrong on the server' });
  }
});
server.listen(PORT, () => console.log(`Blood Bank running at http://localhost:${PORT}`));
