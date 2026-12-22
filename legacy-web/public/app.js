// Blood Bank front-end
const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const fmtDate = (iso) => iso ? new Date(iso + (iso.length === 10 ? 'T00:00:00' : 'Z')).toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' }) : '—';
const todayIso = () => new Date().toISOString().slice(0, 10);
const tel = (p) => `tel:${String(p).replace(/[^\d+]/g, '')}`;

let META = null;
let findGroup = null;

async function api(method, url, body) {
  const r = await fetch(url, { method, headers: body ? { 'Content-Type': 'application/json' } : {}, body: body ? JSON.stringify(body) : undefined });
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(data.error || `Request failed (${r.status})`);
  return data;
}
function toast(msg, err = false) {
  const t = $('#toast');
  t.textContent = msg; t.className = 'show' + (err ? ' err' : '');
  clearTimeout(t._h); t._h = setTimeout(() => (t.className = ''), 3200);
}
const debounce = (fn, ms = 250) => { let h; return (...a) => { clearTimeout(h); h = setTimeout(() => fn(...a), ms); }; };

// ---------- Tabs ----------
const loaders = { dashboard: loadDashboard, find: loadFind, donors: loadDonors, requests: loadRequests, stock: loadStock };
function show(tab) {
  $$('#tabs button').forEach((b) => b.classList.toggle('active', b.dataset.tab === tab));
  $$('.view').forEach((v) => v.classList.toggle('active', v.id === tab));
  history.replaceState(null, '', '#' + tab);
  loaders[tab]();
}
function refresh() { const t = $('.view.active').id; loaders[t](); }

// ---------- Dashboard ----------
async function loadDashboard() {
  const s = await api('GET', '/api/stats');
  const total = s.stock.reduce((a, b) => a + b.units, 0);
  $('#kpis').innerHTML = [
    ['Registered donors', s.donors],
    ['Eligible today', s.eligible],
    ['Active requests', s.open_requests, s.critical ? `${s.critical} critical` : ''],
    ['Units in stock', total],
    ['Expiring in 7 days', s.expiring_soon],
  ].map(([l, v, sub]) => `<div class="kpi ${sub ? 'alert' : ''}"><div class="label">${l}</div><div class="value">${v}</div>${sub ? `<div class="muted">${sub}</div>` : ''}</div>`).join('');
  $('#dash-stock').innerHTML = stockTiles(s.stock);
  $('#stock-note').textContent = 'red = 2 units or fewer';
  const max = Math.max(1, ...s.by_group.map((g) => g.donors));
  $('#dash-groups').innerHTML = s.by_group.map((g) => `
    <div class="bar">
      <div class="track" title="${g.eligible} eligible of ${g.donors}">
        <div class="fill el" style="height:${(g.eligible / max) * 100}%"></div>
        <div class="fill" style="height:${(g.donors / max) * 100}%"></div>
      </div>
      <div class="lbl">${g.blood_group}</div><div class="num">${g.eligible} / ${g.donors}</div>
    </div>`).join('');
  const reqs = (await api('GET', '/api/requests?status=active')).slice(0, 5);
  $('#dash-requests').innerHTML = reqs.length ? reqs.map(requestCard).join('') : empty('No active requests', 'When someone needs blood, their request shows here.');
}
function stockTiles(stock) {
  return stock.map((s) => `
    <div class="tile ${s.units <= 2 ? 'low' : ''}">
      <div class="g">${s.blood_group}</div>
      <div class="u">${s.units}</div>
      <div class="s">${s.units ? 'next expiry ' + fmtDate(s.next_expiry) : 'none in stock'}</div>
    </div>`).join('');
}
const empty = (title, text, action = '') => `<div class="empty"><strong>${title}</strong>${text}${action ? `<div style="margin-top:10px">${action}</div>` : ''}</div>`;

// ---------- Find blood ----------
function loadFind() {
  if (!$('#find-groups').children.length) {
    $('#find-groups').innerHTML = META.groups.map((g) => `<button type="button" data-g="${g}">${g}</button>`).join('');
  }
  renderFind();
}
async function renderFind() {
  $$('#find-groups button').forEach((b) => b.classList.toggle('on', b.dataset.g === findGroup));
  if (!findGroup) { $('#find-result').innerHTML = ''; return; }
  const q = new URLSearchParams({ group: findGroup, compatible: '1', district: $('#find-district').value, eligible: $('#find-eligible').checked ? '1' : '' });
  const [donors, stock] = await Promise.all([api('GET', '/api/donors?' + q), api('GET', '/api/stock')]);
  const comp = META.compatible[findGroup];
  const inStock = stock.summary.filter((s) => comp.includes(s.blood_group));
  const units = inStock.reduce((a, b) => a + b.units, 0);
  $('#find-result').innerHTML = `
    <div class="panel">
      <div class="summary-bar">
        <div><span class="muted">Patient</span><br><span class="badge group">${findGroup}</span></div>
        <div><span class="muted">Can receive from</span><br>${comp.map((g) => `<span class="badge group">${g}</span>`).join(' ')}</div>
        <div><span class="muted">Units in stock</span><br><strong>${units}</strong> ${inStock.filter((s) => s.units).map((s) => `<span class="muted">${s.blood_group}: ${s.units}</span>`).join(' · ')}</div>
        <div style="margin-left:auto"><button class="btn primary" data-action="new-request" data-group="${findGroup}">Post a request</button></div>
      </div>
    </div>
    ${donors.length ? `<div class="donor-cards">${donors.map((d) => donorCard(d)).join('')}</div>`
      : `<div class="panel">${empty('No matching donors', 'Try clearing the district filter or the "eligible today" box, or post a request so the bank can follow up.')}</div>`}`;
}
function donorCard(d, requestId) {
  return `<div class="dcard">
    <div class="name"><span>${esc(d.full_name)}</span><span class="badge group">${d.blood_group}</span></div>
    <div class="muted">${esc(d.district)}${d.address ? ', ' + esc(d.address) : ''} · ${d.age} yrs · ${esc(d.gender)}</div>
    <div class="row">
      <a class="phone" href="${tel(d.phone)}">${esc(d.phone)}</a>
      ${eligBadge(d)}
    </div>
    <div class="row">
      <span class="muted">Last donated ${d.last_donation ? fmtDate(d.last_donation) : 'never'}</span>
      ${d.eligible ? `<button class="btn small ghost" data-action="donate" data-id="${d.id}" ${requestId ? `data-request="${requestId}"` : ''}>Record donation</button>` : ''}
    </div>
  </div>`;
}
function eligBadge(d) {
  if (d.eligible) return '<span class="badge ok">Eligible</span>';
  const r = d.reasons[0] || 'Not eligible';
  const cls = r.startsWith('Next donation') ? 'warn' : 'no';
  return `<span class="badge ${cls}" title="${esc(d.reasons.join(', '))}">${esc(r.replace('Next donation from ', 'From '))}</span>`;
}

// ---------- Donors ----------
async function loadDonors() {
  const q = new URLSearchParams({ search: $('#d-search').value, group: $('#d-group').value, district: $('#d-district').value, eligible: $('#d-eligible').checked ? '1' : '' });
  $('#export-csv').href = '/api/donors.csv?' + q;
  const rows = await api('GET', '/api/donors?' + q);
  const tb = $('#donor-table tbody');
  tb.innerHTML = rows.length ? rows.map((d) => `
    <tr>
      <td><strong>${esc(d.full_name)}</strong><span class="sub">${esc(d.email || '')}${d.medical_notes ? ` · ⚕ ${esc(d.medical_notes)}` : ''}</span></td>
      <td><span class="badge group">${d.blood_group}</span></td>
      <td class="tabnum"><a href="${tel(d.phone)}">${esc(d.phone)}</a>${d.emergency_contact ? `<span class="sub">Emerg: ${esc(d.emergency_contact)}</span>` : ''}</td>
      <td>${d.age} · ${esc(d.gender[0])}</td>
      <td class="tabnum">${d.weight_kg} kg</td>
      <td>${esc(d.district)}<span class="sub">${esc(d.address || '')}</span></td>
      <td>${d.last_donation ? fmtDate(d.last_donation) : '<span class="muted">Never</span>'}</td>
      <td>${eligBadge(d)}</td>
      <td class="actions">
        ${d.eligible ? `<button class="btn small ghost" data-action="donate" data-id="${d.id}">Donate</button>` : ''}
        <button class="btn small ghost" data-action="edit-donor" data-id="${d.id}">Edit</button>
        <button class="btn small ghost" data-action="delete-donor" data-id="${d.id}" data-name="${esc(d.full_name)}">Delete</button>
      </td>
    </tr>`).join('')
    : `<tr><td colspan="9">${empty('No donors found', 'Change the filters, or register the first donor.', '<button class="btn primary" data-action="new-donor">Register donor</button>')}</td></tr>`;
  $('#donor-count').textContent = `${rows.length} donor${rows.length === 1 ? '' : 's'} · ${rows.filter((d) => d.eligible).length} eligible today`;
}

// ---------- Requests ----------
function requestCard(r) {
  const active = r.status === 'Open' || r.status === 'Partially fulfilled';
  const pct = Math.min(100, Math.round((r.received / r.units) * 100));
  const urg = r.urgency === 'Critical' ? '<span class="badge crit">Critical</span>' : r.urgency === 'Urgent' ? '<span class="badge urgent">Urgent</span>' : '';
  const status = r.status === 'Fulfilled' ? '<span class="badge ok">Fulfilled</span>' : r.status === 'Cancelled' ? '<span class="badge no">Cancelled</span>' : `<span class="badge warn">${r.status}</span>`;
  return `<div class="req ${r.urgency === 'Critical' && active ? 'critical' : ''} ${active ? '' : 'done'}">
    <div class="bg">${r.blood_group}</div>
    <div>
      <div class="title">${esc(r.patient_name)} · ${r.units} unit${r.units > 1 ? 's' : ''} ${esc(r.component)} ${urg} ${status}</div>
      <div class="meta">${esc(r.hospital)}, ${esc(r.district)}${r.needed_by ? ` · needed by ${fmtDate(r.needed_by)}` : ''}${r.reason ? ` · ${esc(r.reason)}` : ''}</div>
      <div class="meta">Contact: ${esc(r.contact_name)} · <a href="${tel(r.contact_phone)}">${esc(r.contact_phone)}</a></div>
      ${r.received !== undefined ? `<div class="meta">${r.received} of ${r.units} received${active && r.in_stock !== undefined ? ` · ${r.in_stock} compatible in stock · ${r.matching_donors} eligible donors` : ''}</div><div class="progress"><span style="width:${pct}%"></span></div>` : ''}
    </div>
    ${active ? `<div class="acts">
      <button class="btn small primary" data-action="match" data-id="${r.id}">Find donors</button>
      ${r.in_stock ? `<button class="btn small ghost" data-action="issue" data-id="${r.id}">Issue from stock</button>` : ''}
      <button class="btn small ghost" data-action="cancel-request" data-id="${r.id}">Cancel</button>
    </div>` : ''}
  </div>`;
}
async function loadRequests() {
  const rows = await api('GET', '/api/requests?status=' + encodeURIComponent($('#r-status').value));
  $('#request-list').innerHTML = rows.length ? rows.map(requestCard).join('')
    : empty('No requests here', 'Post a request when a patient needs blood.', '<button class="btn primary" data-action="new-request">New request</button>');
}
async function openMatch(id) {
  const m = await api('GET', `/api/requests/${id}/matches`);
  const r = m.request;
  $('#match-title').textContent = `Donors for ${r.patient_name} (${r.blood_group}, ${r.units - r.received} unit${r.units - r.received === 1 ? '' : 's'} still needed)`;
  const eligible = m.donors.filter((d) => d.eligible);
  const later = m.donors.filter((d) => !d.eligible);
  $('#match-content').innerHTML = `
    <p class="muted">Compatible groups: ${m.compatible_groups.join(', ')}. Same group and same district (${esc(r.district)}) are listed first. Call a donor, and record the donation once they have given blood.</p>
    ${eligible.length ? `<div class="donor-cards">${eligible.map((d) => donorCard(d, r.id)).join('')}</div>` : empty('No eligible donors right now', 'Issue units from stock, or check the donors who become eligible soon below.')}
    ${later.length ? `<h2 style="margin-top:18px">Not eligible today</h2><div class="donor-cards">${later.map((d) => donorCard(d)).join('')}</div>` : ''}`;
  $('#match-dialog').showModal();
}

// ---------- Stock ----------
async function loadStock() {
  const s = await api('GET', '/api/stock');
  $('#stock-summary').innerHTML = stockTiles(s.summary);
  const soon = new Date(Date.now() + 7 * 864e5).toISOString().slice(0, 10);
  $('#lot-table tbody').innerHTML = s.lots.length ? s.lots.map((l) => `
    <tr>
      <td><span class="badge group">${l.blood_group}</span></td>
      <td class="tabnum">${l.units}</td>
      <td>${fmtDate(l.collected_on)}</td>
      <td>${fmtDate(l.expires_on)} ${l.expired ? '<span class="badge crit">Expired</span>' : l.expires_on <= soon ? '<span class="badge warn">Soon</span>' : ''}</td>
      <td>${esc(l.source || '')}</td>
      <td class="actions"><button class="btn small ghost" data-action="discard" data-id="${l.id}">Discard</button></td>
    </tr>`).join('') : `<tr><td colspan="6">${empty('Stock is empty', 'Record a donation or add units.')}</td></tr>`;
}

// ---------- Forms ----------
function formData(form) {
  const o = {};
  for (const el of form.elements) {
    if (!el.name) continue;
    o[el.name] = el.type === 'checkbox' ? el.checked : el.value.trim();
  }
  return o;
}
function openForm(dialogId, values = {}) {
  const dlg = $('#' + dialogId), form = $('form', dlg);
  form.reset();
  $('.form-error', form).textContent = '';
  for (const [k, v] of Object.entries(values)) {
    const el = form.elements[k];
    if (!el) continue;
    if (el.type === 'checkbox') el.checked = !!v; else el.value = v ?? '';
  }
  dlg.showModal();
  setTimeout(() => form.querySelector('input:not([type=hidden]),select')?.focus(), 30);
}
async function submitForm(form, fn) {
  const btn = $('button[type=submit]', form);
  btn.disabled = true;
  $('.form-error', form).textContent = '';
  try { await fn(formData(form)); form.closest('dialog').close(); refresh(); }
  catch (e) { $('.form-error', form).textContent = e.message; }
  finally { btn.disabled = false; }
}

let editingDonor = null;
async function openDonor(id) {
  editingDonor = id || null;
  $('#donor-title').textContent = id ? 'Edit donor' : 'Register as a donor';
  $('#donor-submit').textContent = id ? 'Save changes' : 'Register donor';
  $('#consent-row').hidden = !!id;
  const v = id ? await api('GET', '/api/donors/' + id) : { available: true };
  openForm('donor-dialog', v);
  const dob = $('#donor-form').elements.dob;
  dob.max = todayIso();
}
$('#donor-form').addEventListener('submit', (e) => {
  e.preventDefault();
  submitForm(e.target, async (d) => {
    if (editingDonor) { await api('PUT', '/api/donors/' + editingDonor, d); toast('Donor updated'); }
    else { await api('POST', '/api/donors', d); toast('Thank you! Donor registered'); }
  });
});
$('#request-form').addEventListener('submit', (e) => {
  e.preventDefault();
  submitForm(e.target, async (d) => {
    const r = await api('POST', '/api/requests', d);
    toast('Request posted – showing matching donors');
    setTimeout(() => openMatch(r.id), 200);
  });
});
$('#donation-form').addEventListener('submit', (e) => {
  e.preventDefault();
  submitForm(e.target, async (d) => {
    await api('POST', '/api/donations', d);
    toast(d.request_id ? 'Donation recorded against the request' : 'Donation recorded and added to stock');
    if ($('#match-dialog').open) $('#match-dialog').close();
  });
});
$('#stock-form').addEventListener('submit', (e) => {
  e.preventDefault();
  submitForm(e.target, async (d) => { await api('POST', '/api/stock', d); toast('Units added'); });
});

async function openDonation(id, requestId) {
  const d = await api('GET', '/api/donors/' + id);
  $('#donation-who').textContent = `${d.full_name} · ${d.blood_group} · ${d.phone}`;
  $('#donation-hint').textContent = requestId
    ? `This unit goes straight to request #${requestId}. Next eligible date updates automatically.`
    : `This unit goes into stock and expires in ${META.rules.SHELF_LIFE_DAYS} days.`;
  openForm('donation-dialog', { donor_id: id, request_id: requestId || '', donated_on: todayIso() });
}

// ---------- Global clicks ----------
document.addEventListener('click', async (e) => {
  const t = e.target.closest('[data-tab],[data-goto],[data-action],[data-close],#find-groups button');
  if (!t) return;
  try {
    if (t.dataset.tab) return show(t.dataset.tab);
    if (t.dataset.goto) return show(t.dataset.goto);
    if (t.hasAttribute('data-close')) return t.closest('dialog').close();
    if (t.dataset.g) { findGroup = t.dataset.g; return renderFind(); }
    const id = t.dataset.id;
    switch (t.dataset.action) {
      case 'new-donor': return openDonor();
      case 'edit-donor': return openDonor(id);
      case 'new-request': return openForm('request-dialog', { blood_group: t.dataset.group || '', units: 1 });
      case 'add-stock': return openForm('stock-dialog', { collected_on: todayIso(), units: 1 });
      case 'donate': return openDonation(id, t.dataset.request);
      case 'match': return openMatch(id);
      case 'delete-donor':
        if (!confirm(`Delete donor "${t.dataset.name}" and their donation history? This cannot be undone.`)) return;
        await api('DELETE', '/api/donors/' + id); toast('Donor deleted'); return refresh();
      case 'cancel-request':
        if (!confirm('Cancel this request?')) return;
        await api('PATCH', `/api/requests/${id}/status`, { status: 'Cancelled' }); toast('Request cancelled'); return refresh();
      case 'issue': {
        const r = await api('POST', `/api/requests/${id}/issue`, {});
        const txt = r.issued.map((i) => `${i.units} × ${i.blood_group}`).join(', ');
        toast(`Issued ${txt}${r.short ? ` – still ${r.short} short` : ''}`); return refresh();
      }
      case 'discard':
        if (!confirm('Discard this lot (expired or damaged)?')) return;
        await api('DELETE', '/api/stock/' + id); toast('Lot discarded'); return refresh();
    }
  } catch (err) { toast(err.message, true); }
});
$$('dialog').forEach((d) => d.addEventListener('click', (e) => { if (e.target === d) d.close(); }));

$('#d-search').addEventListener('input', debounce(loadDonors));
$('#d-district').addEventListener('input', debounce(loadDonors));
$('#d-group').addEventListener('change', loadDonors);
$('#d-eligible').addEventListener('change', loadDonors);
$('#r-status').addEventListener('change', loadRequests);
$('#find-district').addEventListener('input', debounce(renderFind));
$('#find-eligible').addEventListener('change', renderFind);

// ---------- Boot ----------
(async () => {
  META = await api('GET', '/api/meta');
  const opts = META.groups.map((g) => `<option>${g}</option>`).join('');
  $$('select[name=blood_group]').forEach((s) => s.insertAdjacentHTML('beforeend', opts));
  $('#d-group').insertAdjacentHTML('beforeend', opts);
  const start = location.hash.slice(1);
  show(loaders[start] ? start : 'dashboard');
})();
