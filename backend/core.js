// Blood Bank API core – shared by the Node server (server.js) and Cloudflare Worker (worker.js)
const crypto = require('node:crypto');
const { AsyncLocalStorage } = require('node:async_hooks');
const { types } = require('pg');

const TOKEN_DAYS = 60;
types.setTypeParser(1082, (v) => v);            // DATE -> 'YYYY-MM-DD'
types.setTypeParser(1700, (v) => Number(v));     // NUMERIC -> number
types.setTypeParser(20, (v) => Number(v));       // BIGINT -> number

// Each request runs with its own database pool + secret (Workers cannot share connections between requests)
const als = new AsyncLocalStorage();
const store = () => als.getStore();
const db = () => store().pool;
const q = (text, params) => db().query(text, params).then((r) => r.rows);
const one = async (text, params) => (await q(text, params))[0];
const runWith = (pool, jwtSecret, fn, extra = {}) => als.run({ pool, jwtSecret, tasks: extra.tasks || null, fcm: extra.fcm || null, admins: extra.admins || '' }, fn);

// ---------- Domain rules ----------
const GROUPS = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
const COMPATIBLE = { // recipient -> donor groups whose red cells they can receive
  'O-': ['O-'], 'O+': ['O+', 'O-'], 'A-': ['A-', 'O-'], 'A+': ['A+', 'A-', 'O+', 'O-'],
  'B-': ['B-', 'O-'], 'B+': ['B+', 'B-', 'O+', 'O-'], 'AB-': ['AB-', 'A-', 'B-', 'O-'], 'AB+': GROUPS,
};
const CAN_GIVE_TO = Object.fromEntries(GROUPS.map((g) => [g, GROUPS.filter((r) => COMPATIBLE[r].includes(g))]));
const RULES = { MIN_AGE: 18, MAX_AGE: 65, MIN_WEIGHT: 45, GAP_DAYS: { Male: 90, Female: 120, Other: 120 }, SHELF_LIFE_DAYS: 35 };

const today = () => new Date().toISOString().slice(0, 10);
const addDays = (iso, n) => { const d = new Date(iso + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
function ageOf(dob) {
  const b = new Date(dob + 'T00:00:00Z'), n = new Date();
  let a = n.getUTCFullYear() - b.getUTCFullYear();
  if (n.getUTCMonth() < b.getUTCMonth() || (n.getUTCMonth() === b.getUTCMonth() && n.getUTCDate() < b.getUTCDate())) a--;
  return a;
}
function eligibility(d) {
  const age = ageOf(d.dob), reasons = [];
  if (age < RULES.MIN_AGE) reasons.push(`Under ${RULES.MIN_AGE}`);
  if (age > RULES.MAX_AGE) reasons.push(`Over ${RULES.MAX_AGE}`);
  if (d.weight_kg < RULES.MIN_WEIGHT) reasons.push(`Weight under ${RULES.MIN_WEIGHT} kg`);
  let next_eligible = null;
  if (d.last_donation) {
    next_eligible = addDays(d.last_donation, RULES.GAP_DAYS[d.gender] || 120);
    if (next_eligible > today()) reasons.push(`Can donate again from ${next_eligible}`);
  }
  if (!d.available) reasons.push('Not available right now');
  return { age, eligible: reasons.length === 0, reasons, next_eligible };
}
const withElig = (d) => d && ({ ...d, ...eligibility(d) });

// ---------- Errors & validation ----------
class HttpError extends Error { constructor(status, msg, code) { super(msg); this.status = status; this.code = code; } }
const bad = (msg) => new HttpError(400, msg);
const PHONE_RE = /^\+?[0-9][0-9\s-]{6,16}$/;
const clean = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : String(v).trim());
const normPhone = (p) => String(p || '').replace(/[\s-]/g, '');
function need(b, fields) {
  for (const f of fields) if (clean(b[f]) === null) throw bad(`Please fill in ${f.replace(/_/g, ' ')}`);
}
const isDate = (s) => /^\d{4}-\d{2}-\d{2}$/.test(s) && !isNaN(Date.parse(s));
function donorFields(b) {
  need(b, ['full_name', 'phone', 'blood_group', 'gender', 'dob', 'weight_kg', 'district']);
  if (!GROUPS.includes(b.blood_group)) throw bad('Choose a valid blood group');
  if (!PHONE_RE.test(String(b.phone).trim())) throw bad('Phone number looks wrong. Use digits, e.g. 98XXXXXXXX');
  if (!['Male', 'Female', 'Other'].includes(b.gender)) throw bad('Choose a gender');
  if (!isDate(b.dob)) throw bad('Date of birth is not a valid date');
  if (ageOf(b.dob) < RULES.MIN_AGE) throw bad(`Donors must be at least ${RULES.MIN_AGE} years old`);
  const w = Number(b.weight_kg);
  if (!(w > 20 && w < 250)) throw bad('Weight should be in kg, e.g. 60');
  const last = clean(b.last_donation);
  if (last && (!isDate(last) || last > today())) throw bad('Last donation date cannot be in the future');
  return [clean(b.full_name), normPhone(b.phone), clean(b.email), b.blood_group, b.gender, b.dob, w,
    clean(b.district), clean(b.address), last, clean(b.medical_notes), clean(b.emergency_contact), b.available !== false];
}

// ---------- Auth ----------
const b64u = (buf) => Buffer.from(buf).toString('base64url');
function signToken(user) {
  const head = b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const body = b64u(JSON.stringify({ sub: user.id, role: user.role, exp: Math.floor(Date.now() / 1000) + TOKEN_DAYS * 86400 }));
  const sig = crypto.createHmac('sha256', store().jwtSecret).update(`${head}.${body}`).digest('base64url');
  return `${head}.${body}.${sig}`;
}
function verifyToken(tok) {
  const [h, b, s] = String(tok).split('.');
  if (!h || !b || !s) return null;
  const expect = crypto.createHmac('sha256', store().jwtSecret).update(`${h}.${b}`).digest();
  const got = Buffer.from(s, 'base64url');
  if (got.length !== expect.length || !crypto.timingSafeEqual(got, expect)) return null;
  const p = JSON.parse(Buffer.from(b, 'base64url').toString());
  return p.exp > Date.now() / 1000 ? p : null;
}
// staff are set by e-mail (ADMIN_EMAIL, comma separated)
const adminEmails = (list) => String(list || '').toLowerCase().split(',').map((e) => e.trim()).filter(Boolean);
async function checkStaff(u) {
  if (u.role === 'admin' || !u.email || !adminEmails(store().admins).includes(u.email.toLowerCase())) return u;
  return one("UPDATE users SET role='admin' WHERE id=$1 RETURNING *", [u.id]);
}
const publicUser = (u) => ({ id: u.id, full_name: u.full_name, phone: u.phone, role: u.role,
  email: u.email || null, address: u.address || null, google: !!u.google_sub, mode: u.mode || null });
const MODES = ['patient', 'donor', 'both'];

// ---------- Google sign-in ----------
const GOOGLE_CLIENT_ID = '75489241225-uetv2cfrumpneqou282fmfnjd18h1ojh.apps.googleusercontent.com';
let googleKeys = null; // { keys, until }

async function googleKey(kid) {
  if (!googleKeys || googleKeys.until < Date.now() || !googleKeys.keys[kid]) {
    const res = await fetch('https://www.googleapis.com/oauth2/v3/certs');
    if (!res.ok) throw new HttpError(502, 'Could not reach Google. Try again.');
    const keys = {};
    for (const k of (await res.json()).keys) keys[k.kid] = k;
    googleKeys = { keys, until: Date.now() + 3600e3 };
  }
  const jwk = googleKeys.keys[kid];
  if (!jwk) return null;
  return crypto.webcrypto.subtle.importKey('jwk', jwk, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);
}

async function verifyGoogle(idToken) {
  const fail = () => new HttpError(401, 'Google sign-in failed. Please try again.');
  const [h, b, sig] = String(idToken || '').split('.');
  if (!h || !b || !sig) throw fail();
  let head, p;
  try { head = JSON.parse(Buffer.from(h, 'base64url')); p = JSON.parse(Buffer.from(b, 'base64url')); } catch { throw fail(); }
  if (head.alg !== 'RS256') throw fail();
  const key = await googleKey(head.kid);
  const ok = key && await crypto.webcrypto.subtle.verify('RSASSA-PKCS1-v1_5', key, Buffer.from(sig, 'base64url'), Buffer.from(`${h}.${b}`));
  if (!ok) throw fail();
  if (!['accounts.google.com', 'https://accounts.google.com'].includes(p.iss)) throw fail();
  if (p.aud !== GOOGLE_CLIENT_ID || p.exp < Date.now() / 1000) throw fail();
  if (!p.email_verified) throw new HttpError(401, 'Your Google email is not verified');
  return { sub: String(p.sub), email: String(p.email).toLowerCase(), name: p.name || '' };
}

// short-lived token for finishing sign-up; signed with a different key so it can't be used to log in
const signupKey = () => crypto.createHmac('sha256', store().jwtSecret).update('google-signup').digest();
function signSignup(g) {
  const body = b64u(JSON.stringify({ ...g, exp: Math.floor(Date.now() / 1000) + 30 * 60 }));
  return `${body}.${crypto.createHmac('sha256', signupKey()).update(body).digest('base64url')}`;
}
function readSignup(tok) {
  const [body, s] = String(tok || '').split('.');
  if (!body || !s) return null;
  const expect = crypto.createHmac('sha256', signupKey()).update(body).digest();
  const got = Buffer.from(s, 'base64url');
  if (got.length !== expect.length || !crypto.timingSafeEqual(got, expect)) return null;
  const p = JSON.parse(Buffer.from(body, 'base64url').toString());
  return p.exp > Date.now() / 1000 ? p : null;
}
const requireUser = (ctx) => { if (!ctx.user) throw new HttpError(401, 'Please log in'); return ctx.user; };
const requireAdmin = (ctx) => { requireUser(ctx); if (ctx.user.role !== 'admin') throw new HttpError(403, 'Only blood bank staff can do this'); };

// ---------- Queries ----------
async function findDonors({ group, compatible, district, search, eligible }, isAdmin) {
  const where = [], args = [];
  if (group) {
    const groups = compatible ? COMPATIBLE[group] || [] : [group];
    args.push(groups); where.push(`blood_group = ANY($${args.length})`);
  }
  if (district) { args.push(`%${district}%`); where.push(`district ILIKE $${args.length}`); }
  if (search) { args.push(`%${search}%`); where.push(`(full_name ILIKE $${args.length} OR phone ILIKE $${args.length} OR coalesce(email,'') ILIKE $${args.length} OR coalesce(address,'') ILIKE $${args.length})`); }
  // people who chose "I need blood" only are not listed as donors
  if (!isAdmin) where.push(`consent AND available AND NOT EXISTS (SELECT 1 FROM users u WHERE u.id=donors.user_id AND u.mode='patient')`);
  const rows = await q(`SELECT * FROM donors ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY full_name`, args);
  let out = rows.map(withElig);
  if (eligible) out = out.filter((d) => d.eligible);
  return out;
}
// ---------- Privacy ----------
// Public: "Ram T." + blood group + district + can-donate-now. Contact details only after the donor agrees.
const maskName = (n) => {
  const p = String(n || '').trim().split(/\s+/).filter(Boolean);
  return p.length > 1 ? `${p[0]} ${p[p.length - 1][0].toUpperCase()}.` : (p[0] || '');
};
// A donor who agreed to be contacted (accepted an ask, or offered on a request). Never weight or health notes.
const donorContact = (d) => ({
  id: d.id, full_name: d.full_name, phone: d.phone, blood_group: d.blood_group, gender: d.gender, age: d.age,
  district: d.district, address: d.address, eligible: d.eligible, reasons: d.reasons, next_eligible: d.next_eligible, contact: true,
});
// Placeholders keep app versions before 1.2 from crashing; they never contain real details.
const HIDDEN = { phone: 'Hidden – update the app', age: '–', gender: '–', address: null, last_donation: null, reasons: [], next_eligible: null };
const ASK_LOOKUP = `SELECT DISTINCT ON (donor_id) id, donor_id, status FROM donor_asks
  WHERE requester_id=$1 AND donor_id = ANY($2)
    AND (status IN ('Pending','Accepted') OR (status='Declined' AND responded_at > now() - interval '3 days'))
  ORDER BY donor_id, (status='Accepted') DESC, created_at DESC`;
async function donorListing(rows, user) {
  if (!rows.length) return [];
  const asks = Object.fromEntries((await q(ASK_LOOKUP, [user.id, rows.map((d) => d.id)])).map((a) => [a.donor_id, a]));
  return rows.map((d) => {
    const a = asks[d.id];
    const base = { id: d.id, blood_group: d.blood_group, district: d.district, eligible: d.eligible, is_me: d.user_id === user.id, ask: a ? { id: a.id, status: a.status } : null };
    if (base.is_me || (a && a.status === 'Accepted')) return { ...donorContact(d), ...base };
    return { ...HIDDEN, ...base, full_name: maskName(d.full_name), contact: false };
  });
}
const canSeeRequest = (r, user) => !!user && (user.role === 'admin' || r.user_id === user.id);
// Others see the patient's first name + initial and no family phone number.
const requestPublic = (r) => ({ ...r, patient_name: maskName(r.patient_name), contact_phone: null });

async function stockSummary(client = db()) {
  const { rows } = await client.query(
    `SELECT blood_group, SUM(units)::int AS units, MIN(expires_on) AS next_expiry FROM stock_lots
     WHERE units > 0 AND NOT discarded AND expires_on >= CURRENT_DATE GROUP BY blood_group`);
  const map = Object.fromEntries(rows.map((r) => [r.blood_group, r]));
  return GROUPS.map((g) => map[g] || { blood_group: g, units: 0, next_expiry: null });
}
async function received(requestId, client = db()) {
  const { rows } = await client.query(
    `SELECT (SELECT COALESCE(SUM(units),0) FROM donations WHERE request_id=$1)
          + (SELECT COALESCE(SUM(units),0) FROM stock_issues WHERE request_id=$1) AS n`, [requestId]);
  return Number(rows[0].n);
}
async function refreshStatus(id, client) {
  const r = (await client.query('SELECT units, status FROM requests WHERE id=$1', [id])).rows[0];
  const got = await received(id, client);
  const status = got >= r.units ? 'Fulfilled' : got > 0 ? 'Partially fulfilled' : r.status;
  await client.query('UPDATE requests SET status=$1 WHERE id=$2', [status, id]);
}
async function tx(fn) {
  const c = await db().connect();
  try { await c.query('BEGIN'); const out = await fn(c); await c.query('COMMIT'); return out; }
  catch (e) { await c.query('ROLLBACK'); throw e; }
  finally { c.release(); }
}
async function decorateRequests(rows) {
  if (!rows.length) return rows;
  const stock = Object.fromEntries((await stockSummary()).map((s) => [s.blood_group, s.units]));
  const ids = rows.map((r) => r.id);
  const got = Object.fromEntries((await q(
    `SELECT r.id, (SELECT COALESCE(SUM(units),0) FROM donations d WHERE d.request_id=r.id)
                + (SELECT COALESCE(SUM(units),0) FROM stock_issues s WHERE s.request_id=r.id) AS n,
            (SELECT COUNT(*) FROM request_responses x WHERE x.request_id=r.id) AS responses
     FROM requests r WHERE r.id = ANY($1)`, [ids])).map((r) => [r.id, r]));
  return rows.map((r) => ({
    ...r,
    received: Number(got[r.id].n),
    responses: Number(got[r.id].responses),
    in_stock: COMPATIBLE[r.blood_group].reduce((s, g) => s + (stock[g] || 0), 0),
  }));
}


// ---------- Push notifications (FCM) ----------
let fcmAuth = { token: null, exp: 0, email: null };
async function fcmAccessToken(sa) {
  if (fcmAuth.token && fcmAuth.email === sa.client_email && fcmAuth.exp > Date.now() + 60e3) return fcmAuth.token;
  const now = Math.floor(Date.now() / 1000);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const unsigned = `${enc({ alg: 'RS256', typ: 'JWT' })}.${enc({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  })}`;
  const der = Buffer.from(sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, ''), 'base64');
  const key = await globalThis.crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = Buffer.from(await globalThis.crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, Buffer.from(unsigned))).toString('base64url');
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: `grant_type=${encodeURIComponent('urn:ietf:params:oauth:grant-type:jwt-bearer')}&assertion=${unsigned}.${sig}`,
  });
  const j = await res.json();
  if (!j.access_token) throw new Error(`FCM auth failed: ${j.error || res.status}`);
  fcmAuth = { token: j.access_token, exp: Date.now() + (j.expires_in || 3600) * 1000, email: sa.client_email };
  return fcmAuth.token;
}
async function sendPush(userId, msg) {
  if (!store().fcm || !userId) return;
  const tokens = (await q('SELECT token FROM push_tokens WHERE user_id=$1', [userId])).map((r) => r.token);
  await sendToTokens(tokens, msg);
}
// one alert per phone, a few at a time (Workers limit how many fetches one request can make)
const MAX_ALERTS = 40;
async function sendToTokens(tokens, { title, body, data }) {
  const raw = store().fcm;
  if (!raw || !tokens.length) return;
  const sa = typeof raw === 'string' ? JSON.parse(raw) : raw;
  const access = await fcmAccessToken(sa);
  const strData = Object.fromEntries(Object.entries(data || {}).map(([k, v]) => [k, String(v)]));
  for (let i = 0; i < tokens.length; i += 8) {
    await Promise.all(tokens.slice(i, i + 8).map((token) => sendOne(sa, access, token, title, body, strData)));
  }
}
async function sendOne(sa, access, token, title, body, data) {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST', headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: {
      token, notification: { title, body }, data,
      android: { priority: 'HIGH', notification: { channel_id: 'blood_alerts', sound: 'default', icon: 'ic_stat_blood', color: '#B3261E' } },
    } }),
  });
  if (res.status === 404 || res.status === 400) {
    const code = JSON.stringify(await res.json().catch(() => ({})));
    // app uninstalled / token expired
    if (res.status === 404 || code.includes('UNREGISTERED') || code.includes('registration token')) await q('DELETE FROM push_tokens WHERE token=$1', [token]);
  } else if (!res.ok) {
    console.error('FCM send failed', res.status, await res.text().catch(() => ''));
  }
}
const later = (p) => {
  const safe = p.catch((e) => console.error('push', e.message));
  const t = store().tasks;
  if (t) t.push(safe);
};
const notify = (userId, msg) => later(sendPush(userId, msg));

// ---------- Alert matching donors when a request is posted ----------
// Same district first. Critical requests (or no donor nearby) go to all of Nepal.
async function matchingDonors(r, exceptUser) {
  const rows = (await q(`SELECT d.* FROM donors d JOIN users u ON u.id=d.user_id
      WHERE d.blood_group = ANY($1) AND d.consent AND d.available AND u.id <> $2 AND coalesce(u.mode,'both') <> 'patient'`,
  [COMPATIBLE[r.blood_group], exceptUser || 0])).map(withElig).filter((d) => d.eligible);
  const near = (d) => d.district.trim().toLowerCase() === r.district.trim().toLowerCase();
  const nearby = rows.filter(near);
  const list = r.urgency === 'Critical' || !nearby.length ? rows : nearby;
  // nearby, then exact group, before others
  list.sort((a, b) => (near(b) - near(a)) || ((b.blood_group === r.blood_group) - (a.blood_group === r.blood_group)));
  return { list, wide: list.length > nearby.length };
}
async function alertDonors(r, me) {
  const { list, wide } = await matchingDonors(r, me.id);
  if (!list.length) return { alerted: 0, wide: false };
  const ids = list.map((d) => d.user_id);
  const toks = await q('SELECT user_id, token FROM push_tokens WHERE user_id = ANY($1)', [ids]);
  // keep the donor order, one or two phones each, at most MAX_ALERTS
  const tokens = ids.flatMap((id) => toks.filter((t) => t.user_id === id).map((t) => t.token)).slice(0, MAX_ALERTS);
  const reached = new Set(toks.filter((t) => tokens.includes(t.token)).map((t) => t.user_id)).size;
  const tag = r.urgency === 'Normal' ? '' : ` (${r.urgency})`;
  later(sendToTokens(tokens, {
    title: `\u{1FA78} ${r.blood_group} blood needed${tag}`,
    body: `${r.units} unit${r.units === 1 ? '' : 's'} at ${r.hospital}, ${r.district}. Your blood group can help. Tap to see and offer.`,
    data: { type: 'request', request_id: r.id },
  }));
  await q('UPDATE requests SET alerted=$1 WHERE id=$2', [reached, r.id]);
  return { alerted: reached, matched: list.length, wide };
}

// ---------- Donation tracking ----------
// A donation for a request counts when the family and the donor both say yes (or staff confirm it).
async function finishDonation(c, r, resp, verified, staffId) {
  const d = (await c.query('SELECT * FROM donors WHERE id=$1', [resp.donor_id])).rows[0];
  const don = (await c.query(`INSERT INTO donations (donor_id, request_id, donated_on, units, location, recorded_by, verified)
    VALUES ($1,$2,CURRENT_DATE,1,$3,$4,$5) RETURNING *`, [d.id, r.id, `${r.hospital}, ${r.district}`, staffId || null, verified])).rows[0];
  await c.query('UPDATE request_responses SET donation_id=$1 WHERE id=$2', [don.id, resp.id]);
  await c.query('UPDATE donors SET last_donation=GREATEST(COALESCE(last_donation, $1::date), $1::date) WHERE id=$2', [don.donated_on, d.id]);
  await refreshStatus(r.id, c);
  const next = eligibility({ ...d, last_donation: don.donated_on, available: true }).next_eligible;
  notify(d.user_id, {
    title: '\u2764\uFE0F Thank you for donating!',
    body: `Your donation for ${maskName(r.patient_name)} is recorded. You can donate again from ${next}.`,
    data: { type: 'request', request_id: r.id },
  });
  if (r.user_id && r.user_id !== staffId) {
    notify(r.user_id, {
      title: `\u2705 Donation recorded: ${maskName(d.full_name)}`,
      body: `${maskName(d.full_name)}'s donation for ${maskName(r.patient_name)} is counted on your request.`,
      data: { type: 'request', request_id: r.id },
    });
  }
  return don;
}
// side: 'family' (owner / staff) or 'donor'
async function answerDonation(ctx, r, donorId, side, said) {
  const isStaff = ctx.user.role === 'admin' && side === 'family';
  return tx(async (c) => {
    const resp = (await c.query('SELECT * FROM request_responses WHERE request_id=$1 AND donor_id=$2 FOR UPDATE', [r.id, donorId])).rows[0];
    if (!resp) throw new HttpError(404, 'This donor has not offered on this request');
    if (resp.donation_id) throw new HttpError(422, 'This donation is already recorded');
    const col = side === 'family' ? 'family_said' : 'donor_said';
    await c.query(`UPDATE request_responses SET ${col}=$1 WHERE id=$2`, [said ? 'yes' : 'no', resp.id]);
    const now = { ...resp, [col]: said ? 'yes' : 'no' };
    if (said && (isStaff || (now.family_said === 'yes' && now.donor_said === 'yes'))) {
      await finishDonation(c, r, resp, isStaff ? 'staff' : 'family+donor', isStaff ? ctx.user.id : null);
      return { status: 'recorded' };
    }
    if (said) {
      // ask the other side to confirm
      const d = (await c.query('SELECT user_id, full_name FROM donors WHERE id=$1', [donorId])).rows[0];
      if (side === 'family') {
        notify(d.user_id, {
          title: `\u{1FA78} Did you donate for ${maskName(r.patient_name)}?`,
          body: `The family says you gave blood at ${r.hospital}. Tap to confirm so it is counted.`,
          data: { type: 'request', request_id: r.id },
        });
      } else if (r.user_id) {
        notify(r.user_id, {
          title: `${maskName(d.full_name)} says they donated`,
          body: `Please confirm that ${maskName(d.full_name)} gave blood for ${maskName(r.patient_name)}.`,
          data: { type: 'request', request_id: r.id },
        });
      }
      return { status: 'waiting' };
    }
    return { status: 'no' };
  });
}
// Where a donation stands, for the app
const donationState = (x) => (x.donation_id ? 'recorded'
  : x.family_said === 'no' || x.donor_said === 'no' ? (x.family_said === 'yes' || x.donor_said === 'yes' ? 'disputed' : 'no')
    : x.family_said === 'yes' ? 'family_said_yes' : x.donor_said === 'yes' ? 'donor_said_yes' : 'offered');

// ---------- Routes ----------
const routes = [];
const route = (method, pattern, handler) => {
  const keys = [];
  const re = new RegExp('^' + pattern.replace(/:(\w+)/g, (_, k) => { keys.push(k); return '(\\d+)'; }) + '$');
  routes.push({ method, re, keys, handler });
};

route('GET', '/api/health', async () => ({ ok: true, db: (await one('SELECT 1 AS ok')).ok === 1 }));
route('GET', '/api/meta', () => ({ groups: GROUPS, compatible: COMPATIBLE, can_give_to: CAN_GIVE_TO, rules: RULES }));

// Auth
// phone + password login was removed in v1.6; old app versions get this message
const oldLogin = () => { throw new HttpError(410, 'Phone login was removed. Please update the app from the website and continue with Google.'); };
route('POST', '/api/auth/register', oldLogin);
route('POST', '/api/auth/login', oldLogin);
route('POST', '/api/auth/google', async ({ body }) => {
  const g = await verifyGoogle(body.id_token);
  const u = await one('SELECT * FROM users WHERE google_sub=$1', [g.sub]);
  if (u) {
    const me = await checkStaff(u);
    return { token: signToken(me), user: publicUser(me) };
  }
  // new user: the app asks for phone, name and address, then calls /google/complete
  return { new_user: true, signup_token: signSignup(g), name: g.name, email: g.email };
});
route('POST', '/api/auth/google/complete', async ({ body }) => {
  const g = readSignup(body.signup_token);
  if (!g) throw new HttpError(401, 'Sign-up took too long. Please continue with Google again.');
  need(body, ['full_name', 'phone', 'address']);
  const phone = normPhone(body.phone);
  if (!PHONE_RE.test(phone)) throw bad('Phone number looks wrong. Use digits, e.g. 98XXXXXXXX');
  if (await one('SELECT 1 FROM users WHERE google_sub=$1', [g.sub])) throw new HttpError(409, 'This Google account is already registered. Continue with Google to log in.');
  if (await one('SELECT 1 FROM users WHERE phone=$1', [phone])) throw new HttpError(409, 'This phone number is already used by another account.');
  const mode = MODES.includes(body.mode) ? body.mode : null;
  const u = await checkStaff(await one('INSERT INTO users (full_name, phone, google_sub, email, address, mode) VALUES ($1,$2,$3,$4,$5,$6) RETURNING *',
    [clean(body.full_name), phone, g.sub, g.email, clean(body.address), mode]));
  await q('UPDATE donors SET user_id=$1 WHERE phone=$2 AND user_id IS NULL', [u.id, phone]);
  return { token: signToken(u), user: publicUser(u) };
});
route('POST', '/api/me/google', async (ctx) => {
  const me = requireUser(ctx);
  const g = await verifyGoogle(ctx.body.id_token);
  const other = await one('SELECT id FROM users WHERE google_sub=$1', [g.sub]);
  if (other && other.id !== me.id) throw new HttpError(409, 'This Google account is already used by another account');
  const u = await one('UPDATE users SET google_sub=$1, email=coalesce(email,$2) WHERE id=$3 RETURNING *', [g.sub, g.email, me.id]);
  return { user: publicUser(u) };
});
route('GET', '/api/me', async (ctx) => {
  const me = requireUser(ctx);
  const donor = withElig(await one('SELECT * FROM donors WHERE user_id=$1', [me.id]));
  const history = donor ? await q('SELECT * FROM donations WHERE donor_id=$1 ORDER BY donated_on DESC', [donor.id]) : [];
  const [asks] = await q(`SELECT
      (SELECT COUNT(*)::int FROM donor_asks WHERE donor_id=$2 AND status='Pending') AS incoming_pending,
      (SELECT COUNT(*)::int FROM donor_asks WHERE requester_id=$1 AND status='Pending') AS sent_pending,
      (SELECT COUNT(*)::int FROM donor_asks WHERE requester_id=$1 AND status='Accepted' AND responded_at > now() - interval '7 days') AS sent_accepted`,
  [me.id, donor ? donor.id : 0]);
  // donations waiting for my yes / no
  const confirm = await q(`SELECT x.request_id, d.full_name AS donor_name, r.patient_name, r.hospital, r.blood_group,
        CASE WHEN d.user_id=$1 THEN 'donor' ELSE 'family' END AS side
      FROM request_responses x JOIN donors d ON d.id=x.donor_id JOIN requests r ON r.id=x.request_id
      WHERE x.donation_id IS NULL AND x.created_at > now() - interval '30 days' AND (
        (d.user_id=$1 AND x.family_said='yes' AND x.donor_said IS NULL) OR
        (r.user_id=$1 AND x.donor_said='yes' AND x.family_said IS NULL))
      ORDER BY x.created_at DESC LIMIT 20`, [me.id]);
  return {
    user: publicUser(me), donor: donor || null, history, asks,
    confirm: confirm.map((c) => ({ ...c, donor_name: maskName(c.donor_name), patient_name: maskName(c.patient_name) })),
  };
});
route('PUT', '/api/me/mode', async (ctx) => {
  const me = requireUser(ctx);
  if (!MODES.includes(ctx.body.mode)) throw bad('Choose how you will use the app');
  return { user: publicUser(await one('UPDATE users SET mode=$1 WHERE id=$2 RETURNING *', [ctx.body.mode, me.id])) };
});
route('PUT', '/api/me/push-token', async (ctx) => {
  const me = requireUser(ctx);
  const token = clean(ctx.body.token);
  if (!token || token.length > 4096) throw bad('Invalid push token');
  await q(`INSERT INTO push_tokens (token, user_id, updated_at) VALUES ($1,$2,now())
           ON CONFLICT (token) DO UPDATE SET user_id=EXCLUDED.user_id, updated_at=now()`, [token, me.id]);
  return { ok: true };
});
route('DELETE', '/api/me/push-token', async (ctx) => {
  const me = requireUser(ctx);
  await q('DELETE FROM push_tokens WHERE user_id=$1 AND token=$2', [me.id, clean(ctx.query.token) || '']);
  return { ok: true };
});
route('PUT', '/api/me/donor', async (ctx) => {
  const me = requireUser(ctx);
  const f = donorFields(ctx.body);
  const existing = await one('SELECT id FROM donors WHERE user_id=$1', [me.id]);
  try {
    if (existing) {
      await q(`UPDATE donors SET full_name=$1, phone=$2, email=$3, blood_group=$4, gender=$5, dob=$6, weight_kg=$7, district=$8,
               address=$9, last_donation=$10, medical_notes=$11, emergency_contact=$12, available=$13 WHERE id=$14`, [...f, existing.id]);
    } else {
      if (!ctx.body.consent) throw bad('Please agree that people who need blood can find you and ask you to donate');
      await q(`INSERT INTO donors (full_name, phone, email, blood_group, gender, dob, weight_kg, district, address, last_donation,
               medical_notes, emergency_contact, available, user_id) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14)`, [...f, me.id]);
    }
  } catch (e) {
    if (e.code === '23505') throw new HttpError(409, 'Another donor already uses this phone number');
    throw e;
  }
  return withElig(await one('SELECT * FROM donors WHERE user_id=$1', [me.id]));
});
route('PATCH', '/api/me/donor/availability', async (ctx) => {
  const me = requireUser(ctx);
  const d = await one('UPDATE donors SET available=$1 WHERE user_id=$2 RETURNING *', [!!ctx.body.available, me.id]);
  if (!d) throw new HttpError(404, 'Create your donor profile first');
  return withElig(d);
});
route('DELETE', '/api/me/donor', async (ctx) => {
  const me = requireUser(ctx);
  await q('DELETE FROM donors WHERE user_id=$1', [me.id]);
  return { ok: true };
});

route('DELETE', '/api/me', async (ctx) => {
  const me = requireUser(ctx);
  if (me.role === 'admin') {
    const [{ n }] = await q("SELECT COUNT(*)::int AS n FROM users WHERE role='admin'");
    if (n <= 1) throw new HttpError(422, 'You are the only staff account. Make someone else staff before deleting your account.');
  }
  await q('DELETE FROM donors WHERE user_id=$1', [me.id]);
  await q('DELETE FROM users WHERE id=$1', [me.id]);
  return { ok: true };
});

// Staff: manage app accounts
route('GET', '/api/users', async (ctx) => {
  requireAdmin(ctx);
  const text = clean(ctx.query.q);
  if (text) {
    return q(`SELECT u.id, u.full_name, u.phone, u.email, u.role, u.mode, u.created_at, d.id AS donor_id, d.blood_group,
        (SELECT COUNT(*)::int FROM requests r WHERE r.user_id=u.id) AS requests
      FROM users u LEFT JOIN donors d ON d.user_id=u.id
      WHERE u.full_name ILIKE $1 OR u.phone ILIKE $1 OR coalesce(u.email,'') ILIKE $1 ORDER BY u.full_name LIMIT 50`, [`%${text}%`]);
  }
  // app 1.6 looks up one phone number
  const phone = normPhone(ctx.query.phone);
  if (!phone) throw bad('Enter a phone number');
  const u = await one(`SELECT u.id, u.full_name, u.phone, u.role, u.created_at, d.id AS donor_id, d.blood_group
    FROM users u LEFT JOIN donors d ON d.user_id=u.id WHERE u.phone=$1`, [phone]);
  if (!u) throw new HttpError(404, 'No account uses this phone number');
  return u;
});
route('PATCH', '/api/users/:id/role', async (ctx) => {
  requireAdmin(ctx);
  const role = ctx.body.role;
  if (!['user', 'admin'].includes(role)) throw bad('Role must be user or admin');
  if (ctx.params.id === ctx.user.id && role !== 'admin') throw new HttpError(422, 'You cannot remove your own staff access');
  const u = await one('UPDATE users SET role=$1 WHERE id=$2 RETURNING id, full_name, phone, role', [role, ctx.params.id]);
  if (!u) throw new HttpError(404, 'Account not found');
  return u;
});

// ---------- Ask a donor (privacy-first contact) ----------
const ASKS_PER_DAY = 15;
route('POST', '/api/donors/:id/ask', async (ctx) => {
  const me = requireUser(ctx);
  const d = await one('SELECT * FROM donors WHERE id=$1 AND consent AND available', [ctx.params.id]);
  if (!d) throw new HttpError(404, 'This donor is not available right now');
  if (d.user_id === me.id) throw bad('This is your own donor profile');
  const message = clean(ctx.body.message);
  let requestId = ctx.body.request_id ? Number(ctx.body.request_id) : null;
  if (requestId) {
    const r = await one(`SELECT * FROM requests WHERE id=$1 AND ${ACTIVE}`, [requestId]);
    if (!r) throw bad('That request is no longer open');
    if (r.user_id !== me.id && me.role !== 'admin') throw new HttpError(403, 'You can only link your own request');
    if (!COMPATIBLE[r.blood_group].includes(d.blood_group)) throw bad(`${d.blood_group} blood is not safe for a ${r.blood_group} patient`);
  } else if (!message || message.length < 10) {
    throw bad('Tell the donor where and when blood is needed (at least 10 letters), or choose your request');
  }
  if (message && message.length > 500) throw bad('Message is too long');
  const prev = (await q(ASK_LOOKUP, [me.id, [d.id]]))[0];
  if (prev && prev.status === 'Declined') throw new HttpError(422, 'This donor is not available. Please ask other donors.');
  if (prev) return { id: prev.id, status: prev.status, existing: true };
  if (me.role !== 'admin') {
    const [{ n }] = await q("SELECT COUNT(*)::int AS n FROM donor_asks WHERE requester_id=$1 AND created_at > now() - interval '1 day'", [me.id]);
    if (n >= ASKS_PER_DAY) throw new HttpError(429, `You can ask up to ${ASKS_PER_DAY} donors a day. Post a request so donors can offer to help.`);
  }
  const ask = await one(`INSERT INTO donor_asks (requester_id, donor_id, request_id, message) VALUES ($1,$2,$3,$4) RETURNING id, status`, [me.id, d.id, requestId, message]);
  const linked = requestId ? await one('SELECT blood_group, hospital, district FROM requests WHERE id=$1', [requestId]) : null;
  notify(d.user_id, {
    title: `\u{1FA78} ${linked ? linked.blood_group : d.blood_group} blood needed`,
    body: linked
      ? `${maskName(me.full_name)} is asking you to donate at ${linked.hospital}, ${linked.district}. Tap to accept or decline.`
      : `${maskName(me.full_name)} is asking you to donate: "${message.slice(0, 90)}". Tap to accept or decline.`,
    data: { type: 'ask', ask_id: ask.id },
  });
  return ask;
});
const ASK_REQUEST_COLS = `r.id AS r_id, r.patient_name AS r_patient, r.blood_group AS r_group, r.units AS r_units, r.component AS r_component,
  r.hospital AS r_hospital, r.district AS r_district, r.urgency AS r_urgency, r.needed_by AS r_needed_by, r.status AS r_status`;
const askRequest = (a) => a.r_id ? { id: a.r_id, patient_name: a.r_patient, blood_group: a.r_group, units: a.r_units, component: a.r_component,
  hospital: a.r_hospital, district: a.r_district, urgency: a.r_urgency, needed_by: a.r_needed_by, status: a.r_status } : null;
route('GET', '/api/asks', async (ctx) => {
  const me = requireUser(ctx);
  const myDonor = await one('SELECT id FROM donors WHERE user_id=$1', [me.id]);
  const incoming = myDonor ? (await q(`SELECT a.*, u.full_name AS u_name, u.phone AS u_phone, ${ASK_REQUEST_COLS}
      FROM donor_asks a JOIN users u ON u.id=a.requester_id LEFT JOIN requests r ON r.id=a.request_id
      WHERE a.donor_id=$1 AND a.status <> 'Cancelled' ORDER BY (a.status='Pending') DESC, a.created_at DESC LIMIT 100`, [myDonor.id])).map((a) => ({
    id: a.id, status: a.status, message: a.message, created_at: a.created_at, responded_at: a.responded_at, request: askRequest(a),
    // The donor sees who is asking; the asker's phone only after the donor accepts
    requester: { full_name: a.u_name, phone: a.status === 'Accepted' ? a.u_phone : null },
  })) : [];
  const sent = (await q(`SELECT a.id AS ask_id, a.status AS ask_status, a.message AS ask_message, a.created_at AS ask_created, a.responded_at AS ask_responded,
      d.*, ${ASK_REQUEST_COLS}
      FROM donor_asks a JOIN donors d ON d.id=a.donor_id LEFT JOIN requests r ON r.id=a.request_id
      WHERE a.requester_id=$1 AND a.status <> 'Cancelled' ORDER BY a.created_at DESC LIMIT 100`, [me.id])).map((a) => {
    const d = withElig(a);
    return {
      id: a.ask_id, status: a.ask_status, message: a.ask_message, created_at: a.ask_created, responded_at: a.ask_responded, request: askRequest(a),
      donor: a.ask_status === 'Accepted' ? donorContact(d) : { id: d.id, full_name: maskName(d.full_name), blood_group: d.blood_group, district: d.district, contact: false },
    };
  });
  return { incoming, sent };
});
async function myAsk(ctx) {
  const me = requireUser(ctx);
  const a = await one(`SELECT a.* FROM donor_asks a JOIN donors d ON d.id=a.donor_id WHERE a.id=$1 AND d.user_id=$2`, [ctx.params.id, me.id]);
  if (!a) throw new HttpError(404, 'Ask not found');
  if (a.status !== 'Pending') throw new HttpError(422, `You already ${a.status === 'Accepted' ? 'accepted' : 'answered'} this`);
  return a;
}
route('POST', '/api/asks/:id/accept', async (ctx) => {
  const a = await myAsk(ctx);
  await q("UPDATE donor_asks SET status='Accepted', responded_at=now() WHERE id=$1", [a.id]);
  // Count it as an offer on the linked request, so the family sees it there too
  if (a.request_id) {
    await q(`INSERT INTO request_responses (request_id, donor_id, message) SELECT $1,$2,$3 WHERE EXISTS (SELECT 1 FROM requests WHERE id=$1 AND ${ACTIVE})
      ON CONFLICT (request_id, donor_id) DO NOTHING`, [a.request_id, a.donor_id, 'Accepted your ask']);
  }
  const u = await one('SELECT full_name, phone FROM users WHERE id=$1', [a.requester_id]);
  const donor = await one('SELECT full_name, blood_group FROM donors WHERE id=$1', [a.donor_id]);
  notify(a.requester_id, {
    title: `\u2705 ${maskName(donor.full_name)} (${donor.blood_group}) accepted your ask`,
    body: 'Open the app to see their phone number and call them.',
    data: { type: 'ask_sent', ask_id: a.id },
  });
  return { ok: true, requester: u };
});
route('POST', '/api/asks/:id/decline', async (ctx) => {
  const a = await myAsk(ctx);
  await q("UPDATE donor_asks SET status='Declined', responded_at=now() WHERE id=$1", [a.id]);
  notify(a.requester_id, {
    title: 'A donor is not available',
    body: 'Your ask was declined. Please ask other compatible donors.',
    data: { type: 'ask_sent', ask_id: a.id },
  });
  return { ok: true };
});
route('DELETE', '/api/asks/:id', async (ctx) => {
  const me = requireUser(ctx);
  const a = await one("UPDATE donor_asks SET status='Cancelled', responded_at=now() WHERE id=$1 AND requester_id=$2 AND status='Pending' RETURNING id", [ctx.params.id, me.id]);
  if (!a) throw new HttpError(404, 'This ask cannot be cancelled');
  return { ok: true };
});

// Public stats
route('GET', '/api/stats', async () => {
  const donors = (await q('SELECT * FROM donors WHERE consent')).map(withElig);
  const [reqs] = await q(`SELECT COUNT(*) FILTER (WHERE status IN ('Open','Partially fulfilled'))::int AS open,
      COUNT(*) FILTER (WHERE status IN ('Open','Partially fulfilled') AND urgency='Critical')::int AS critical,
      COUNT(*) FILTER (WHERE status='Fulfilled')::int AS fulfilled FROM requests`);
  const [don] = await q('SELECT COALESCE(SUM(units),0)::int AS n FROM donations');
  const [exp] = await q(`SELECT COALESCE(SUM(units),0)::int AS n FROM stock_lots WHERE units>0 AND NOT discarded
      AND expires_on BETWEEN CURRENT_DATE AND CURRENT_DATE + 7`);
  return {
    donors: donors.length, eligible: donors.filter((d) => d.eligible).length,
    open_requests: reqs.open, critical: reqs.critical, fulfilled: reqs.fulfilled,
    donations: don.n, expiring_soon: exp.n, stock: await stockSummary(),
    by_group: GROUPS.map((g) => ({ blood_group: g, donors: donors.filter((d) => d.blood_group === g).length, eligible: donors.filter((d) => d.blood_group === g && d.eligible).length })),
  };
});

// Donors (search needs login: phone numbers are personal data)
route('GET', '/api/donors', async (ctx) => {
  requireUser(ctx);
  const isAdmin = ctx.user.role === 'admin';
  const qy = ctx.query;
  if (qy.group && !GROUPS.includes(qy.group)) throw bad('Unknown blood group');
  const rows = await findDonors({ group: qy.group, compatible: qy.compatible === '1', district: qy.district, search: qy.search, eligible: qy.eligible === '1' }, isAdmin);
  return isAdmin ? rows : donorListing(rows, ctx.user);
});
route('GET', '/api/donors/:id', async (ctx) => {
  requireAdmin(ctx);
  const d = withElig(await one('SELECT * FROM donors WHERE id=$1', [ctx.params.id]));
  if (!d) throw new HttpError(404, 'Donor not found');
  return { ...d, history: await q('SELECT * FROM donations WHERE donor_id=$1 ORDER BY donated_on DESC', [d.id]) };
});
route('POST', '/api/donors', async (ctx) => {
  requireAdmin(ctx);
  const f = donorFields(ctx.body);
  try {
    const u = await one('SELECT id FROM users WHERE phone=$1', [f[1]]);
    const d = await one(`INSERT INTO donors (full_name, phone, email, blood_group, gender, dob, weight_kg, district, address, last_donation,
      medical_notes, emergency_contact, available, user_id) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14) RETURNING *`, [...f, u ? u.id : null]);
    return withElig(d);
  } catch (e) {
    if (e.code === '23505') throw new HttpError(409, 'A donor with this phone number is already registered');
    throw e;
  }
});
route('PUT', '/api/donors/:id', async (ctx) => {
  requireAdmin(ctx);
  const f = donorFields(ctx.body);
  try {
    const d = await one(`UPDATE donors SET full_name=$1, phone=$2, email=$3, blood_group=$4, gender=$5, dob=$6, weight_kg=$7, district=$8,
      address=$9, last_donation=$10, medical_notes=$11, emergency_contact=$12, available=$13 WHERE id=$14 RETURNING *`, [...f, ctx.params.id]);
    if (!d) throw new HttpError(404, 'Donor not found');
    return withElig(d);
  } catch (e) {
    if (e.code === '23505') throw new HttpError(409, 'Another donor already uses this phone number');
    throw e;
  }
});
route('DELETE', '/api/donors/:id', async (ctx) => {
  requireAdmin(ctx);
  await q('DELETE FROM donors WHERE id=$1', [ctx.params.id]);
  return { ok: true };
});

// Donations (staff record them at the bank / camp)
route('POST', '/api/donations', async (ctx) => {
  requireAdmin(ctx);
  const b = ctx.body;
  need(b, ['donor_id']);
  const d = await one('SELECT * FROM donors WHERE id=$1', [b.donor_id]);
  if (!d) throw new HttpError(404, 'Donor not found');
  const el = eligibility({ ...d, available: true });
  if (!el.eligible && !b.override) throw new HttpError(422, `This donor cannot donate yet: ${el.reasons.join(', ')}`);
  const on = clean(b.donated_on) || today();
  if (!isDate(on) || on > today()) throw bad('Donation date cannot be in the future');
  return tx(async (c) => {
    let requestId = b.request_id ? Number(b.request_id) : null;
    if (requestId) {
      const r = (await c.query('SELECT * FROM requests WHERE id=$1', [requestId])).rows[0];
      if (!r) throw new HttpError(404, 'Request not found');
      if (!COMPATIBLE[r.blood_group].includes(d.blood_group)) throw new HttpError(422, `${d.blood_group} blood is not safe for a ${r.blood_group} patient`);
    }
    const don = (await c.query(`INSERT INTO donations (donor_id, request_id, donated_on, units, location, hemoglobin, recorded_by)
      VALUES ($1,$2,$3,1,$4,$5,$6) RETURNING *`, [d.id, requestId, on, clean(b.location), b.hemoglobin ? Number(b.hemoglobin) : null, ctx.user.id])).rows[0];
    await c.query('UPDATE donors SET last_donation=GREATEST(COALESCE(last_donation, $1::date), $1::date) WHERE id=$2', [on, d.id]);
    if (requestId) {
      await c.query(`UPDATE request_responses SET donation_id=$1, family_said='yes', donor_said='yes'
        WHERE request_id=$2 AND donor_id=$3 AND donation_id IS NULL`, [don.id, requestId, d.id]);
      await refreshStatus(requestId, c);
    } else await c.query(`INSERT INTO stock_lots (blood_group, units, collected_on, expires_on, source, donation_id) VALUES ($1,1,$2,$3,$4,$5)`,
      [d.blood_group, on, addDays(on, RULES.SHELF_LIFE_DAYS), `Donation by ${d.full_name}`, don.id]);
    return don;
  });
});

route('GET', '/api/donations', async (ctx) => {
  requireAdmin(ctx);
  return q(`SELECT x.*, d.full_name AS donor_name, d.blood_group, d.phone AS donor_phone,
      r.patient_name, r.hospital, r.district AS request_district, u.full_name AS recorded_by_name
    FROM donations x JOIN donors d ON d.id=x.donor_id LEFT JOIN requests r ON r.id=x.request_id
    LEFT JOIN users u ON u.id=x.recorded_by ORDER BY x.donated_on DESC, x.id DESC LIMIT 300`);
});

// Requests
const ACTIVE = "status IN ('Open','Partially fulfilled')";
const ORDER = `CASE WHEN ${ACTIVE} THEN 0 ELSE 1 END, CASE urgency WHEN 'Critical' THEN 0 WHEN 'Urgent' THEN 1 ELSE 2 END, created_at DESC`;
route('GET', '/api/requests', async (ctx) => {
  const where = [], args = [];
  const st = ctx.query.status;
  // Active list hides requests that are clearly out of date (owner/staff can still see them under "mine"/"all")
  if (st === 'active' || !st) where.push(`${ACTIVE} AND (needed_by IS NULL OR needed_by >= CURRENT_DATE - 1) AND created_at > now() - interval '30 days'`);
  else if (st !== 'all') { args.push(st); where.push(`status=$${args.length}`); }
  if (ctx.query.group) { args.push(ctx.query.group); where.push(`blood_group=$${args.length}`); }
  let order = ORDER;
  if (ctx.query.for_me === '1') {
    requireUser(ctx);
    const d = await one('SELECT blood_group, district FROM donors WHERE user_id=$1', [ctx.user.id]);
    if (!d) throw new HttpError(422, 'Create your donor profile first');
    args.push(CAN_GIVE_TO[d.blood_group]); where.push(`blood_group = ANY($${args.length})`);
    args.push(ctx.user.id); where.push(`user_id IS DISTINCT FROM $${args.length}`);
    args.push(d.district.trim().toLowerCase()); order = `(lower(trim(district)) = $${args.length}) DESC, ${ORDER}`;
  }
  if (ctx.query.mine === '1') { requireUser(ctx); args.push(ctx.user.id); where.push(`user_id=$${args.length}`); }
  let rows = await q(`SELECT * FROM requests ${where.length ? 'WHERE ' + where.join(' AND ') : ''} ORDER BY ${order} LIMIT 200`, args);
  rows = await decorateRequests(rows);
  return rows.map((r) => (canSeeRequest(r, ctx.user) ? r : requestPublic(r)));
});
route('POST', '/api/requests', async (ctx) => {
  const me = requireUser(ctx);
  const b = ctx.body;
  need(b, ['patient_name', 'blood_group', 'units', 'hospital', 'district', 'contact_name', 'contact_phone']);
  if (!GROUPS.includes(b.blood_group)) throw bad('Choose a valid blood group');
  if (!PHONE_RE.test(String(b.contact_phone).trim())) throw bad('Contact phone looks wrong');
  const u = Number(b.units);
  if (!(Number.isInteger(u) && u >= 1 && u <= 20)) throw bad('Units must be between 1 and 20');
  if (b.urgency && !['Normal', 'Urgent', 'Critical'].includes(b.urgency)) throw bad('Choose an urgency');
  const nb = clean(b.needed_by);
  if (nb && !isDate(nb)) throw bad('Needed-by date is not valid');
  if (nb && nb < addDays(today(), -1)) throw bad('Needed-by date is in the past');
  const r = await one(`INSERT INTO requests (user_id, patient_name, blood_group, units, component, hospital, district, contact_name, contact_phone, urgency, needed_by, reason)
    VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12) RETURNING *`,
    [me.id, clean(b.patient_name), b.blood_group, u, clean(b.component) || 'Whole blood', clean(b.hospital), clean(b.district),
      clean(b.contact_name), normPhone(b.contact_phone), b.urgency || 'Normal', nb, clean(b.reason)]);
  const sent = await alertDonors(r, me);
  return { ...r, alerted: sent.alerted, matched: sent.matched || 0, wide: sent.wide };
});
route('GET', '/api/requests/:id', async (ctx) => {
  requireUser(ctx);
  const r = await one('SELECT * FROM requests WHERE id=$1', [ctx.params.id]);
  if (!r) throw new HttpError(404, 'Request not found');
  const isOwner = r.user_id === ctx.user.id, isAdmin = ctx.user.role === 'admin';
  const [dr] = await decorateRequests([r]);
  const myDonor = await one('SELECT id, blood_group FROM donors WHERE user_id=$1', [ctx.user.id]);
  const iResponded = myDonor ? !!(await one('SELECT 1 FROM request_responses WHERE request_id=$1 AND donor_id=$2', [r.id, myDonor.id])) : false;
  // Family phone + full patient name: owner, staff, and donors who offered to help
  const out = { ...(isOwner || isAdmin || iResponded ? dr : requestPublic(dr)), compatible_groups: COMPATIBLE[r.blood_group], is_owner: isOwner };
  out.can_respond = !!myDonor && COMPATIBLE[r.blood_group].includes(myDonor.blood_group);
  out.i_responded = iResponded;
  if (iResponded) {
    const mine = await one('SELECT * FROM request_responses WHERE request_id=$1 AND donor_id=$2', [r.id, myDonor.id]);
    out.my_donation = donationState(mine);
  }
  if (isOwner || isAdmin) {
    // Donors who offered agreed to be contacted
    out.responders = (await q(`SELECT x.message, x.created_at AS responded_at, x.family_said, x.donor_said, x.donation_id, d.*
      FROM request_responses x JOIN donors d ON d.id=x.donor_id
      WHERE x.request_id=$1 ORDER BY x.created_at`, [r.id])).map((d) => ({
      ...donorContact(withElig(d)), message: d.message, responded_at: d.responded_at, donation: donationState(d),
    }));
    const donors = await findDonors({ group: r.blood_group, compatible: true }, false);
    const sameDistrict = (d) => d.district.toLowerCase() === r.district.toLowerCase() ? 0 : 1;
    donors.sort((a, b) => (b.eligible - a.eligible) || ((a.blood_group === r.blood_group ? 0 : 1) - (b.blood_group === r.blood_group ? 0 : 1)) || (sameDistrict(a) - sameDistrict(b)));
    out.matches = isAdmin ? donors.map(donorContact) : await donorListing(donors, ctx.user);
  }
  return out;
});
route('POST', '/api/requests/:id/respond', async (ctx) => {
  const me = requireUser(ctx);
  const r = await one(`SELECT * FROM requests WHERE id=$1 AND ${ACTIVE}`, [ctx.params.id]);
  if (!r) throw new HttpError(404, 'This request is no longer open');
  const d = await one('SELECT * FROM donors WHERE user_id=$1', [me.id]);
  if (!d) throw new HttpError(422, 'Create your donor profile first');
  if (!COMPATIBLE[r.blood_group].includes(d.blood_group)) throw new HttpError(422, `Your ${d.blood_group} blood is not safe for a ${r.blood_group} patient`);
  const el = eligibility(d);
  if (!el.eligible) throw new HttpError(422, `You cannot donate yet: ${el.reasons.join(', ')}`);
  const first = await one(`INSERT INTO request_responses (request_id, donor_id, message) VALUES ($1,$2,$3)
           ON CONFLICT (request_id, donor_id) DO UPDATE SET message=EXCLUDED.message RETURNING (xmax = 0) AS inserted`, [r.id, d.id, clean(ctx.body.message)]);
  if (first.inserted && r.user_id !== me.id) {
    notify(r.user_id, {
      title: `\u{1FA78} A ${d.blood_group} donor offered to help`,
      body: `${maskName(d.full_name)} can donate for ${maskName(r.patient_name)}. Open the request to call them.`,
      data: { type: 'request', request_id: r.id },
    });
  }
  return { ok: true, contact_name: r.contact_name, contact_phone: r.contact_phone };
});
route('DELETE', '/api/requests/:id/respond', async (ctx) => {
  const me = requireUser(ctx);
  await q('DELETE FROM request_responses WHERE request_id=$1 AND donation_id IS NULL AND donor_id=(SELECT id FROM donors WHERE user_id=$2)', [ctx.params.id, me.id]);
  return { ok: true };
});
// family (or staff): "this donor gave blood" / "did not"
route('POST', '/api/requests/:id/responses/:donor/donated', async (ctx) => {
  requireUser(ctx);
  const r = await one('SELECT * FROM requests WHERE id=$1', [ctx.params.id]);
  if (!r) throw new HttpError(404, 'Request not found');
  if (r.user_id !== ctx.user.id && ctx.user.role !== 'admin') throw new HttpError(403, 'Only the family who posted this request can confirm donors');
  return answerDonation(ctx, r, ctx.params.donor, 'family', ctx.body.donated !== false);
});
// donor: "I donated" / "I did not"
route('POST', '/api/requests/:id/donated', async (ctx) => {
  const me = requireUser(ctx);
  const r = await one('SELECT * FROM requests WHERE id=$1', [ctx.params.id]);
  if (!r) throw new HttpError(404, 'Request not found');
  const d = await one('SELECT id FROM donors WHERE user_id=$1', [me.id]);
  if (!d) throw new HttpError(422, 'Create your donor profile first');
  return answerDonation({ ...ctx, user: { ...me, role: 'user' } }, r, d.id, 'donor', ctx.body.donated !== false);
});
route('PATCH', '/api/requests/:id/status', async (ctx) => {
  requireUser(ctx);
  const r = await one('SELECT * FROM requests WHERE id=$1', [ctx.params.id]);
  if (!r) throw new HttpError(404, 'Request not found');
  if (r.user_id !== ctx.user.id && ctx.user.role !== 'admin') throw new HttpError(403, 'Only the person who posted this request can change it');
  if (!['Open', 'Fulfilled', 'Cancelled'].includes(ctx.body.status)) throw bad('Invalid status');
  return one('UPDATE requests SET status=$1 WHERE id=$2 RETURNING *', [ctx.body.status, r.id]);
});
route('POST', '/api/requests/:id/issue', async (ctx) => {
  requireAdmin(ctx);
  return tx(async (c) => {
    const r = (await c.query('SELECT * FROM requests WHERE id=$1 FOR UPDATE', [ctx.params.id])).rows[0];
    if (!r) throw new HttpError(404, 'Request not found');
    const remaining = r.units - await received(r.id, c);
    if (remaining <= 0) throw new HttpError(422, 'This request already has all its units');
    let left = Math.min(Number(ctx.body.units) || remaining, remaining);
    // Same group first, other compatible groups next, O- last (keep universal donors for emergencies)
    const comp = COMPATIBLE[r.blood_group];
    const order = [r.blood_group, ...comp.filter((g) => g !== r.blood_group && g !== 'O-'), ...(r.blood_group !== 'O-' && comp.includes('O-') ? ['O-'] : [])];
    const issued = [];
    for (const g of order) {
      if (!left) break;
      const lots = (await c.query(`SELECT * FROM stock_lots WHERE blood_group=$1 AND units>0 AND NOT discarded AND expires_on>=CURRENT_DATE
        ORDER BY expires_on FOR UPDATE`, [g])).rows;
      for (const lot of lots) {
        if (!left) break;
        const n = Math.min(lot.units, left);
        await c.query('UPDATE stock_lots SET units=units-$1 WHERE id=$2', [n, lot.id]);
        await c.query('INSERT INTO stock_issues (request_id, lot_id, blood_group, units, issued_by) VALUES ($1,$2,$3,$4,$5)', [r.id, lot.id, g, n, ctx.user.id]);
        issued.push({ blood_group: g, units: n });
        left -= n;
      }
    }
    if (!issued.length) throw new HttpError(422, 'No safe blood in stock for this patient. Contact matching donors instead.');
    await refreshStatus(r.id, c);
    return { issued, short: left };
  });
});

// Stock
route('GET', '/api/stock', async (ctx) => {
  const out = { summary: await stockSummary() };
  if (ctx.user && ctx.user.role === 'admin') {
    out.lots = await q(`SELECT *, expires_on < CURRENT_DATE AS expired FROM stock_lots WHERE units>0 AND NOT discarded ORDER BY expires_on`);
  }
  return out;
});
route('POST', '/api/stock', async (ctx) => {
  requireAdmin(ctx);
  const b = ctx.body;
  need(b, ['blood_group', 'units']);
  if (!GROUPS.includes(b.blood_group)) throw bad('Choose a valid blood group');
  const u = Number(b.units);
  if (!(Number.isInteger(u) && u > 0 && u <= 500)) throw bad('Units must be a whole number above 0');
  const c = clean(b.collected_on) || today();
  if (!isDate(c)) throw bad('Collected date is not valid');
  const e = clean(b.expires_on) || addDays(c, RULES.SHELF_LIFE_DAYS);
  return one('INSERT INTO stock_lots (blood_group, units, collected_on, expires_on, source) VALUES ($1,$2,$3,$4,$5) RETURNING *',
    [b.blood_group, u, c, e, clean(b.source) || 'Manual entry']);
});
route('DELETE', '/api/stock/:id', async (ctx) => {
  requireAdmin(ctx);
  await q('UPDATE stock_lots SET discarded=TRUE WHERE id=$1', [ctx.params.id]);
  return { ok: true };
});

// ---------- Request handling (platform-neutral) ----------
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
};
/** req: { method, url, authorization, bodyText, ip } -> { status, json } */
async function handle(req) {
  if (req.method === 'OPTIONS') return { status: 204, json: null };
  const url = new URL(req.url, 'http://x');
  const match = routes.find((rt) => rt.method === req.method && rt.re.test(url.pathname));
  if (!match) return { status: 404, json: { error: 'Not found' } };
  try {
    const m = url.pathname.match(match.re);
    const params = Object.fromEntries(match.keys.map((k, i) => [k, Number(m[i + 1])]));
    let body = {};
    if (['POST', 'PUT', 'PATCH'].includes(req.method) && req.bodyText) {
      if (req.bodyText.length > 1e6) throw bad('Request too large');
      try { body = JSON.parse(req.bodyText); } catch { throw bad('Invalid JSON'); }
    }
    let user = null;
    const auth = req.authorization || '';
    if (auth.startsWith('Bearer ')) {
      const p = verifyToken(auth.slice(7));
      if (p) user = await one('SELECT id, full_name, phone, role, email, address, google_sub, mode FROM users WHERE id=$1', [p.sub]);
    }
    const out = await match.handler({ params, body, query: Object.fromEntries(url.searchParams), user, ip: req.ip });
    return { status: req.method === 'POST' ? 201 : 200, json: out };
  } catch (e) {
    if (!e.status) console.error(new Date().toISOString(), req.method, url.pathname, e);
    const msg = e.status ? e.message : e.code === '23514' ? 'Some details are not valid' : 'Something went wrong on the server. Try again.';
    return { status: e.status || (e.code === '23514' ? 400 : 500), json: e.status && e.code ? { error: msg, code: e.code } : { error: msg } };
  }
}

/** Create tables and mark staff accounts (by Google e-mail). Run once per deploy. */
async function setup(schemaSql, admins) {
  await db().query(schemaSql);
  const list = adminEmails(admins);
  if (list.length) await q("UPDATE users SET role='admin' WHERE lower(email) = ANY($1)", [list]);
}

module.exports = { handle, setup, runWith, CORS };
