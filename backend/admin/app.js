'use strict';
// JalLink admin web. Plain JavaScript, no build step. Talks to the same server it is served from.
(() => {
  const API = location.origin;
  const $ = (s, el = document) => el.querySelector(s);
  const main = $('#main');
  let token = null, me = null, counts = {};
  try { token = localStorage.getItem('jl_admin'); } catch { /* storage off */ }

  // ------------------------------------------------------------------ helpers
  const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const rupee = (p) => '₹' + (Number(p || 0) / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 });
  const phone = (p) => { const d = String(p || '').replace(/\D/g, '').slice(-10); return d.length === 10 ? d.slice(0, 5) + ' ' + d.slice(5) : esc(p || '—'); };
  const dt = (v, time = true) => {
    if (!v) return '—';
    const d = new Date(v.length === 10 ? v + 'T00:00:00+05:30' : v);
    const o = { day: 'numeric', month: 'short', timeZone: 'Asia/Kolkata' };
    if (time && v.length > 10) Object.assign(o, { hour: 'numeric', minute: '2-digit' });
    return d.toLocaleString('en-IN', o);
  };
  const ICON = {
    grid: '<rect x="4" y="4" width="7" height="7" rx="2"/><rect x="13" y="4" width="7" height="7" rx="2"/><rect x="4" y="13" width="7" height="7" rx="2"/><rect x="13" y="13" width="7" height="7" rx="2"/>',
    route: '<circle cx="6" cy="18" r="2.5"/><circle cx="18" cy="6" r="2.5"/><path d="M8.5 18H15a3.5 3.5 0 0 0 0-7H9a3.5 3.5 0 0 1 0-7h6.5"/>',
    users: '<circle cx="9" cy="8" r="3.5"/><path d="M3 20c0-3.3 2.7-6 6-6s6 2.7 6 6"/><path d="M16 4.5a3.5 3.5 0 0 1 0 7M21 20c0-2.6-1.6-4.8-4-5.6"/>',
    flag: '<path d="M5 21V4M5 4h11l-2 4 2 4H5"/>',
    wallet: '<rect x="3" y="6" width="18" height="14" rx="3"/><path d="M3 10h18M16 15h2"/>',
    drop: '<path d="M12 3s6 6.5 6 11a6 6 0 0 1-12 0c0-4.5 6-11 6-11z"/>',
    user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-4.4 3.6-8 8-8s8 3.6 8 8"/>',
    gear: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M4.2 4.2l2.1 2.1M17.7 17.7l2.1 2.1M2 12h3M19 12h3M4.2 19.8l2.1-2.1M17.7 6.3l2.1-2.1"/>',
    shield: '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/>',
    chat: '<path d="M4 5h16v11H9l-5 4z"/>',
    search: '<circle cx="11" cy="11" r="6.5"/><path d="M20 20l-4-4"/>',
  };
  const ic = (n, s = 18) => `<svg aria-hidden="true" width="${s}" height="${s}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${ICON[n]}</svg>`;
  const chip = (t, k = '') => `<span class="chip ${k}">${esc(t)}</span>`;
  const STATUS = {
    pending: ['Waiting', 'warn'], approved: ['Approved', 'ok'], suspended: ['Suspended', 'bad'], closed: ['Closed', 'grey'],
    active: ['Running', 'ok'], requested: ['Asked', 'warn'], ended: ['Ended', 'grey'], declined: ['Declined', 'grey'], expired: ['Not answered', 'grey'], cancelled: ['Cancelled', 'grey'],
    open: ['Open', 'warn'], customer_right: ['Customer right', 'bad'], partner_right: ['Partner right', 'ok'], redelivered: ['Brought again', 'ok'],
    sent: ['Sent', 'ok'], failed: ['Failed', 'bad'], to_pay: ['To pay', 'warn'], paid: ['Paid', 'ok'], to_arrange: ['To arrange', 'warn'], arranged: ['Arranged', 'ok'],
    tracking: ['Tracking', ''], qualified: ['Qualified', 'warn'], captured: ['Paid', 'ok'], held: ['On hold', 'warn'], released: ['Released', 'grey'], closed_s: ['Closed', 'grey'],
  };
  const st = (s) => { const [t, k] = STATUS[s] || [s, 'grey']; return chip(t, k); };
  const table = (cols, rows, empty = 'Nothing here yet.') => rows.length
    ? `<div class="tbl"><table><thead><tr>${cols.map((c) => `<th>${c}</th>`).join('')}</tr></thead><tbody>${rows.join('')}</tbody></table></div>`
    : `<div class="tbl"><p class="empty">${empty}</p></div>`;
  const head = (title, sub = '', right = '') => `<div class="head"><div><h1>${title}</h1>${sub ? `<p>${sub}</p>` : ''}</div>${right}</div>`;
  const toast = (msg, bad) => { const t = $('#toast'); t.textContent = msg; t.className = 'toast show' + (bad ? ' bad' : ''); clearTimeout(toast.t); toast.t = setTimeout(() => (t.className = 'toast'), 3200); };

  async function api(method, path, body) {
    const r = await fetch(API + path, { method, headers: { 'content-type': 'application/json', ...(token ? { authorization: 'Bearer ' + token } : {}) }, body: body ? JSON.stringify(body) : undefined });
    let j = {};
    try { j = await r.json(); } catch { /* not JSON */ }
    if (r.status === 401) { signOut(); throw new Error('Please sign in again.'); }
    if (!r.ok) throw Object.assign(new Error(j.message || 'Something went wrong. Try again.'), { code: j.error });
    return j;
  }
  // Run an action from a button, show the result, then redraw the page.
  async function act(btn, fn, okMsg) {
    if (btn) btn.disabled = true;
    try { await fn(); if (okMsg) toast(okMsg); await render(); }
    catch (e) { toast(e.message, true); if (btn) btn.disabled = false; }
  }

  // A small form in a dialog. fields: [{name,label,type,value,options,placeholder,required}]
  function ask({ title, text = '', fields = [], ok = 'Save', danger = false }) {
    const dlg = $('#dlg'), form = $('#dlgForm');
    form.innerHTML = `<h2>${esc(title)}</h2>${text ? `<p class="muted" style="margin:0">${text}</p>` : ''}
      ${fields.map((f) => `<label class="field"><span>${esc(f.label)}</span>${f.type === 'select'
        ? `<select name="${f.name}">${f.options.map(([v, t]) => `<option value="${esc(v)}" ${String(v) === String(f.value ?? '') ? 'selected' : ''}>${esc(t)}</option>`).join('')}</select>`
        : f.type === 'textarea' ? `<textarea name="${f.name}" placeholder="${esc(f.placeholder || '')}">${esc(f.value || '')}</textarea>`
        : `<input name="${f.name}" type="${f.type || 'text'}" value="${esc(f.value ?? '')}" placeholder="${esc(f.placeholder || '')}" ${f.required ? 'required' : ''} ${f.step ? `step="${f.step}"` : ''}>`}</label>`).join('')}
      <div class="actions"><button class="btn" value="cancel" formnovalidate>Cancel</button><button class="btn ${danger ? 'red' : 'p'}" value="ok">${esc(ok)}</button></div>`;
    return new Promise((res) => {
      dlg.onclose = () => res(dlg.returnValue === 'ok' ? Object.fromEntries(new FormData(form)) : null);
      dlg.returnValue = ''; dlg.showModal();
      const first = form.querySelector('input,select,textarea'); if (first) first.focus();
    });
  }

  // ------------------------------------------------------------------ sign in
  function showLogin() { $('#shell').hidden = true; $('#login').hidden = false; $('#lgPhone').focus(); }
  function signOut() { token = null; try { localStorage.removeItem('jl_admin'); } catch { /* */ } showLogin(); }
  $('#logout').onclick = signOut;
  let codeSent = false;
  $('#loginForm').onsubmit = async (e) => {
    e.preventDefault();
    const p = $('#lgPhone').value.trim(), btn = $('#lgBtn'); $('#lgErr').textContent = ''; btn.disabled = true;
    try {
      if (!codeSent) {
        await api('POST', '/admin/auth/otp', { phone: p });
        codeSent = true; $('#lgCodeWrap').hidden = false; $('#lgCode').focus(); btn.textContent = 'Sign in';
        $('#loginHint').textContent = 'We sent a code to ' + p + '.';
      } else {
        const r = await api('POST', '/admin/auth/verify', { phone: p, code: $('#lgCode').value.trim() });
        token = r.token; try { localStorage.setItem('jl_admin', token); } catch { /* */ }
        codeSent = false; $('#lgCodeWrap').hidden = true; $('#lgCode').value = ''; btn.textContent = 'Send code';
        await start();
      }
    } catch (err) { $('#lgErr').textContent = err.message; }
    btn.disabled = false;
  };

  // ------------------------------------------------------------------ navigation
  const PAGES = [
    ['today', 'Today', 'grid'], ['partners', 'Partners', 'route', 'partners'], ['customers', 'Customers', 'users'], ['disputes', 'Disputes', 'flag', 'disputes'],
    ['notices', 'Notices', 'flag', 'notices'], ['documents', 'Documents', 'shield', 'documents'],
    ['money', 'Money', 'wallet', 'money'], ['stages', 'Stages and referrals', 'drop', 'stages'], ['managers', 'Managers', 'user'], ['support', 'Help requests', 'chat', 'support'],
    ['business', 'Business Contact', 'search', 'business'], ['banners', 'Ads and banners', 'grid'],
    ['settings', 'Settings', 'gear'], ['admins', 'Admin users', 'shield'],
  ];
  function drawNav(cur) {
    $('#navList').innerHTML = PAGES.filter(([id]) => (id !== 'money' || me.can.money) && (id !== 'admins' || me.can.admins))
      .map(([id, label, icon, badge]) => `<a href="#/${id}" ${cur === id ? 'aria-current="page"' : ''}>${ic(icon)}${label}${badge && counts[badge] ? `<span class="badge">${counts[badge]}</span>` : ''}</a>`).join('');
  }
  async function refreshCounts() {
    try {
      const t = await api('GET', '/admin/today');
      const q = await api('GET', '/admin/queue').catch(() => ({}));
      counts = { partners: t.partners.waiting, disputes: t.disputes.length, money: t.withdrawals.length + (q.bank || 0), stages: t.stages.length + t.referrals.length, support: q.tickets ?? t.support.length,
        notices: q.notices, documents: q.documents, business: (q.listings || 0) + (q.reports || 0) };
    } catch { /* counts are optional */ }
  }

  async function start() {
    try { me = await api('GET', '/admin/me'); } catch { return showLogin(); }
    $('#login').hidden = true; $('#shell').hidden = false;
    $('#meName').textContent = `${me.name} · ${me.role[0].toUpperCase() + me.role.slice(1)}`;
    await refreshCounts();
    render();
  }
  window.addEventListener('hashchange', () => render());

  let seq = 0;
  async function render() {
    if (!me) return;
    const my = ++seq;
    const [, page = 'today', id] = location.hash.split('/');
    drawNav(page);
    try {
      const fn = VIEWS[page] || VIEWS.today;
      const html = await fn(id);
      if (my !== seq) return; // a newer page was opened meanwhile
      main.innerHTML = html;
      wire(page, id);
      document.title = (PAGES.find((p) => p[0] === page)?.[1] || 'Today') + ' · JalLink admin';
    } catch (e) { if (my === seq) main.innerHTML = head('Could not load') + `<p class="error">${esc(e.message)}</p>`; }
  }

  // ------------------------------------------------------------------ views
  const state = { partnerTab: 'pending', q: '', moneyTab: 'withdrawals', adminTab: 'people' };
  const VIEWS = {};
  const WIRES = {};
  function wire(page, id) {
    main.querySelectorAll('[data-go]').forEach((el) => { el.onclick = () => (location.hash = el.dataset.go); });
    main.querySelectorAll('.search input').forEach((inp) => {
      inp.oninput = () => { clearTimeout(inp.t); inp.t = setTimeout(() => { state.q = inp.value; render().then(() => { const i = $('.search input', main); if (i) { i.focus(); i.setSelectionRange(i.value.length, i.value.length); } }); }, 350); };
    });
    if (WIRES[page]) WIRES[page](id);
  }
  const on = (sel, fn) => main.querySelectorAll(sel).forEach((b) => { b.onclick = (e) => { e.stopPropagation(); fn(b, b.dataset); }; });
  const searchBox = (ph) => `<label class="search">${ic('search')}<input type="search" placeholder="${ph}" value="${esc(state.q)}" aria-label="${ph}"></label>`;
  const seg = (items, cur, key) => `<div class="seg" role="group">${items.map(([v, t]) => `<button type="button" data-seg="${key}" data-v="${v}" aria-pressed="${v === cur}">${t}</button>`).join('')}</div>`;
  const wireSeg = () => on('[data-seg]', (b, d) => { state[d.seg] = d.v; render(); });

  // ---- Today
  VIEWS.today = async () => {
    const t = await api('GET', '/admin/today');
    counts = { partners: t.partners.waiting, disputes: t.disputes.length, money: t.withdrawals.length, stages: t.stages.length + t.referrals.length, support: t.support.length };
    const pct = t.deliveries.planned ? Math.round(100 * t.deliveries.delivered / t.deliveries.planned) : 0;
    const svc = Object.entries(me.services).map(([k, v]) => chip(`${{ sms: 'SMS', push: 'Phone notifications', payments: 'Payments', payouts: 'Payouts', maps: 'Google Maps' }[k]}: ${v ? 'live' : 'test mode'}`, v ? 'ok' : 'warn')).join('');
    const list = (title, rows, emptyText) => `<div class="section-title"><h2>${title}</h2></div>${rows.length ? rows.join('') : `<p class="muted" style="margin:0">${emptyText}</p>`}`;
    const item = (go, a, b, right) => `<div class="card row" style="justify-content:space-between;cursor:pointer" data-go="${go}"><div><b>${a}</b><br><span class="muted">${b}</span></div>${right || ''}</div>`;
    return head('Today', dt(t.date, false) + ' · Surat', `<div class="services">${svc}</div>`) + `
      <div class="tiles">
        <div class="card"><p class="k">Bottles delivered</p><p class="v num">${t.deliveries.delivered} <span class="muted" style="font-size:16px">of ${t.deliveries.planned}</span></p><div class="tile-fill"><i style="width:${pct}%"></i></div></div>
        <div class="card"><p class="k">Money in today</p><p class="v num">${rupee(t.collected)}</p><p class="s">Plan and bulk payments</p></div>
        <div class="card"><p class="k">Running plans</p><p class="v num">${t.activePlans}</p><p class="s">${t.deliveries.left} bottle${t.deliveries.left === 1 ? '' : 's'} still to deliver today</p></div>
        <div class="card"><p class="k">Partners</p><p class="v num">${t.partners.approved}</p><p class="s">${t.partners.on_duty} on duty · ${t.partners.waiting} waiting for approval</p></div>
      </div>
      <div class="grid3">
        <div style="display:flex;flex-direction:column;gap:10px">${list('Not received reports', t.disputes.map((d) => item('#/disputes', esc(d.customer) + ' · ' + d.bottles + ' bottle' + (d.bottles > 1 ? 's' : ''), esc(d.partner) + ' · ' + dt(d.created_at), d.partner_reply === 'did_deliver' ? chip('Needs you', 'warn') : chip('Partner fixing', ''))), 'None open.')}</div>
        <div style="display:flex;flex-direction:column;gap:10px">${list('New partners', t.newPartners.map((p) => item('#/partners/' + p.id, esc(p.business_name), esc(p.name) + ' · ' + esc(p.areas || 'no areas yet'), chip('Review', 'warn'))), 'No one waiting.')}</div>
        <div style="display:flex;flex-direction:column;gap:10px">${list('Money to send', [
          ...t.withdrawals.map((w) => item('#/money', esc(w.business_name) + ' · ' + rupee(w.amount), 'Withdrawal · ' + dt(w.requested_at))),
          ...t.stages.map((s) => item('#/stages', esc(s.business_name) + ' reached ' + esc(s.stage), s.reward ? rupee(s.reward) + ' bonus' : 'Arrange the benefit')),
          ...t.referrals.map((r) => item('#/stages', 'Referral bonus for ' + esc(r.referrer), esc(r.referred) + ' qualified')),
        ], 'Nothing to send.')}</div>
      </div>
      ${t.waiting.length ? `<div class="section-title"><h2>Waiting for JalLink</h2><span class="muted">People who asked to be told when a partner delivers to them</span></div>` + table(['City', 'Area', 'People', 'Latest'], t.waiting.map((w) => `<tr><td><b>${esc(w.city)}</b></td><td>${esc(w.area)}</td><td class="num">${w.n}</td><td>${dt(w.latest)}</td></tr>`)) : ''}
      ${t.support.length ? `<div class="section-title"><h2>Support requests</h2><a href="#/support">See all</a></div>` + table(['Who', 'What', 'When'], t.support.map((s) => `<tr><td><b>${esc(s.name || '—')}</b><small>${phone(s.phone)}</small></td><td>${esc(s.message)}</td><td>${dt(s.created_at)}</td></tr>`)) : ''}`;
  };

  // ---- Partners
  VIEWS.partners = async (id) => {
    if (id) return partnerDetail(id);
    const r = await api('GET', '/admin/partners?status=' + state.partnerTab + '&q=' + encodeURIComponent(state.q));
    const c = r.counts;
    return head('Partners', `${c.approved} approved · ${c.pending} waiting`, searchBox('Name, business or phone')) +
      `<div>${seg([['pending', `Waiting ${c.pending}`], ['approved', `Approved ${c.approved}`], ['suspended', `Suspended ${c.suspended}`]], state.partnerTab, 'partnerTab')}</div>` +
      table(['Partner', 'Areas and price (normal / upper floor)', 'Customers', 'Stage', 'Signed up', 'Manager', ''], r.partners.map((p) => `<tr class="click" data-go="#/partners/${p.id}">
        <td><b>${esc(p.business_name || '(setup not finished)')}</b><small>${esc(p.name || '')} · ${phone(p.phone)} · ${esc(p.code)}</small></td>
        <td>${esc(p.areas || '—')}</td><td class="num">${p.customers}</td><td>${esc(cap(p.stage))}<small class="num">${p.lifetime_bottles.toLocaleString('en-IN')} bottles</small></td>
        <td>${dt(p.created_at)}</td><td>${esc(p.manager || '—')}</td><td><button class="btn ${p.status === 'pending' ? 'p' : ''}" data-go="#/partners/${p.id}">${p.status === 'pending' ? 'Review' : 'Open'}</button></td></tr>`),
      state.partnerTab === 'pending' ? 'No partners waiting for approval.' : 'No partners here.');
  };
  WIRES.partners = (id) => { wireSeg(); if (id) wirePartner(id); };
  const cap = (s) => String(s || '').replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase());
  const slotName = { morning: 'Morning', late_morning: 'Late morning', evening: 'Evening' };
  async function partnerDetail(id) {
    const r = await api('GET', '/admin/partners/' + id);
    const p = r.partner;
    const actions = [
      p.status === 'pending' && me.can.partners ? '<button class="btn p" data-a="approve">Approve</button>' : '',
      p.status === 'approved' && me.can.moves ? '<button class="btn" data-a="move">Move deliveries</button>' : '',
      p.status === 'approved' && me.can.partners ? '<button class="btn red" data-a="suspend">Suspend</button>' : '',
      p.status === 'suspended' && me.can.partners ? '<button class="btn p" data-a="reactivate">Reactivate</button>' : '',
    ].join('');
    const flagged = r.disputes.lost30 >= 3;
    return `<p style="margin:0"><a href="#/partners">← Partners</a></p>` +
      head(esc(p.business_name || '(setup not finished)'), `${esc(p.name)} · ${phone(p.phone)} · ${esc(p.code)} · ${st(p.status).replace('chip', 'chip')}${p.approved_at ? ' · approved ' + dt(p.approved_at, false) : ''}`, `<div class="row">${actions}</div>`) +
      (p.suspended_reason ? `<div class="note">Suspended: ${esc(p.suspended_reason)}</div>` : '') +
      (flagged ? `<div class="note" style="background:#FBE4E2;color:var(--red)">Flagged: ${r.disputes.lost30} reports decided for the customer in the last 30 days.</div>` : '') +
      `<div class="cols"><div class="grow">
        <h2>Areas</h2>${table(['Area', 'Type', 'Price (normal / upper)', 'Customers'], r.areas.map((a) => `<tr><td><b>${esc(a.name || a.area_name || a.pincode || '—')}</b></td><td>${a.kind === 'circle' ? 'Circle ' + (a.radius_m / 1000) + ' km' : a.kind === 'pincode' ? 'Pincode ' + esc(a.pincode) : 'Area name'}</td><td class="num">${rupee(a.price_normal)} / ${rupee(a.price_upper)}</td><td class="num">${a.customers}</td></tr>`), 'No areas added yet.')}
        <p class="muted" style="margin:0">Delivery times: ${(p.slots || []).map((s) => slotName[s] || s).join(', ') || 'not set'} · ${p.accepting ? 'taking new customers' : 'not taking new customers'} · ${p.extra_deliveries ? 'available for extra deliveries' : 'no extra deliveries'}</p>
        <h2>Team</h2>${table(['Person', 'Role', 'Route', 'Status'], r.team.map((m) => `<tr><td><b>${esc(m.name)}</b><small>${phone(m.phone)}</small></td><td>${m.role === 'owner' ? 'Owner' : 'Team member'}</td><td class="num">${m.route_no ?? '—'}</td><td>${m.status === 'invited' ? chip('Invited', 'grey') : m.on_duty ? chip('On duty', 'ok') : chip('Off duty', 'grey')}</td></tr>`))}
        ${r.moves.length ? '<h2>Deliveries moved to other partners</h2>' + table(['To', 'From', 'Until', ''], r.moves.map((m) => `<tr><td>${esc(m.to_name)}</td><td>${dt(m.from_date, false)}</td><td>${m.to_date ? dt(m.to_date, false) : 'For good'}</td><td>${me.can.moves ? `<button class="btn" data-endmove="${m.id}">End now</button>` : ''}</td></tr>`)) : ''}
      </div><div class="side">
        <div class="card"><p class="k">Stage</p><p class="v">${esc(cap(p.stage))}</p><p class="s num">${p.lifetime_bottles.toLocaleString('en-IN')} lifetime bottles</p></div>
        <div class="card"><p class="k">Wallet</p><p class="v num">${rupee(r.wallet.available)}</p><p class="s">${rupee(r.wallet.checking)} in the 3-hour check · ${rupee(r.wallet.held)} on hold</p><p class="s">Bank: ${p.bank_last4 ? esc(p.bank_holder) + ' · ••' + esc(p.bank_last4) + ' · ' + esc(p.bank_ifsc) : 'not added'}</p></div>
        <div class="card"><p class="k">Reports, last 30 days</p><p class="v num">${r.disputes.lost30}</p><p class="s">${r.disputes.open} open · 3 flags the partner</p></div>
        <div class="card"><p class="k">Business</p><p class="s">Water source: ${esc(p.water_source || '—')}</p><p class="s">Emergency: ${phone(p.emergency_phone)}</p><p class="s">Manager: ${esc(p.manager || '—')}</p></div>
      </div></div>`;
  }
  function wirePartner(id) {
    on('[data-a=approve]', (b) => act(b, () => api('POST', `/admin/partners/${id}/approve`), 'Approved. The partner has been told.'));
    on('[data-a=reactivate]', (b) => act(b, () => api('POST', `/admin/partners/${id}/reactivate`), 'Reactivated.'));
    on('[data-a=suspend]', async (b) => {
      const f = await ask({ title: 'Suspend this partner?', text: 'Customers can’t find or ask them for plans. Running plans continue; move their deliveries if needed.', fields: [{ name: 'reason', label: 'Reason (kept in the log)', type: 'textarea' }], ok: 'Suspend', danger: true });
      if (f) act(b, () => api('POST', `/admin/partners/${id}/suspend`, f), 'Suspended.');
    });
    on('[data-endmove]', (b, d) => act(b, () => api('DELETE', '/admin/moves/' + d.endmove), 'Move ended. Deliveries return from tomorrow.'));
    on('[data-a=move]', async (b) => {
      const all = await api('GET', '/admin/partners?status=approved');
      const opts = all.partners.filter((p) => p.id !== id).sort((a, z) => z.extra_deliveries - a.extra_deliveries).map((p) => [p.id, p.business_name + (p.extra_deliveries ? ' · available for extra' : '')]);
      if (!opts.length) return toast('No other approved partner to move to.', true);
      const today = new Date().toLocaleDateString('en-CA', { timeZone: 'Asia/Kolkata' });
      const f = await ask({ title: 'Move deliveries', text: 'All of this partner’s customers are delivered by the partner you choose, at the original price. It counts towards the new partner’s stage.', ok: 'Move', fields: [
        { name: 'toPartner', label: 'Deliver by', type: 'select', options: opts },
        { name: 'from', label: 'From', type: 'date', value: today, required: true },
        { name: 'to', label: 'Until (leave empty for good)', type: 'date' },
        { name: 'reason', label: 'Reason', type: 'text' }] });
      if (f) act(b, async () => { const r = await api('POST', '/admin/moves', { fromPartner: id, ...f, to: f.to || null }); toast(`${r.customers} customers moved.`); });
    });
  }

  // ---- Customers
  VIEWS.customers = async (id) => {
    if (id) return customerDetail(id);
    const r = await api('GET', '/admin/customers?q=' + encodeURIComponent(state.q));
    return head('Customers', 'Newest first', searchBox('Phone, name or society')) +
      table(['Customer', 'Plan', 'Mode', 'Partner', 'Valid till', 'Manager'], r.customers.map((c) => `<tr class="click" data-go="#/customers/${c.id}">
        <td><b>${esc(c.name || '—')}</b><small>${phone(c.phone)} · ${esc([c.society, c.area].filter(Boolean).join(', '))}</small></td>
        <td>${c.bottles ? `${c.bottles - c.bottles_used} of ${c.bottles} left<small>${esc(scheduleText(c.schedule))}</small>` : '<span class="muted">No plan</span>'}</td>
        <td>${c.mode ? chip(c.mode === 'benefits' ? 'Benefits' : 'Direct', c.mode === 'benefits' ? 'warn' : '') : '—'}</td><td>${esc(c.partner || '—')}</td><td>${c.valid_till ? dt(String(c.valid_till).slice(0, 10), false) : '—'}</td><td>${esc(c.manager || '—')}</td></tr>`), state.q ? 'No customer matches.' : 'No customers yet.');
  };
  const scheduleText = (s) => ({ daily: 'Every day', alternate: 'Alternate days', weekdays: 'Chosen days' }[s] || s || '');
  async function customerDetail(id) {
    const r = await api('GET', '/admin/customers/' + id);
    const c = r.customer;
    const run = r.plans.find((p) => p.status === 'active' && String(p.start_date) < '2999');
    const acts = me.can.customers ? `<button class="btn" data-a="address">Change address</button><button class="btn" data-a="mode">Switch Direct / Benefits</button>${run ? '<button class="btn" data-a="pause">Give pause days</button>' : ''}` : '';
    return `<p style="margin:0"><a href="#/customers">← Customers</a></p>` +
      head(esc(c.name || '—'), `${phone(c.phone)} · ${c.mode ? (c.mode === 'benefits' ? 'JalLink Benefits' : 'Direct Delivery') : 'mode not chosen yet'} · joined ${dt(c.created_at, false)}`, `<div class="row">${acts}${me.can.managers ? '<button class="btn" data-a="manager">Link manager</button>' : ''}</div>`) +
      `<div class="cols"><div class="grow">
        <h2>Plans</h2>${table(['Partner', 'Plan', 'Status', 'Dates', 'Price'], r.plans.map((p) => `<tr><td>${esc(p.business_name)}</td><td>${p.bottles_used} of ${p.bottles} used<small>${esc(scheduleText(p.schedule))} · ${p.per_delivery} a time</small></td><td>${String(p.start_date) >= '2999' ? chip('Next, after this plan', '') : st(p.status)}</td><td>${String(p.start_date) >= '2999' ? '—' : dt(p.start_date, false) + ' – ' + dt(p.valid_till, false)}<small>${p.pause_days_used ? p.pause_days_used + ' pause days used' : ''}</small></td><td class="num">${rupee(p.price)}/bottle</td></tr>`), 'No plans yet.')}
        <h2>Levels</h2>${table(['With', 'Direction', 'Status'], r.levels.map((l) => `<tr><td>${esc(l.gives ? l.receiver : l.giver)}</td><td>${l.gives ? 'Gives to them' : 'Receives from them'}</td><td>${st(l.status)}</td></tr>`), c.mode === 'benefits' ? 'No levels yet.' : 'Levels are only for JalLink Benefits.')}
      </div><div class="side">
        <div class="card"><p class="k">Address</p><p class="s" style="color:var(--ink)">${esc([c.flat, c.society].filter(Boolean).join(', ') || '—')}</p><p class="s">${esc([c.road, c.landmark, c.area, c.pincode].filter(Boolean).join(', '))}</p><p class="s">Floor ${c.floor ?? '—'} · ${c.has_lift ? 'lift' : 'no lift'}</p>${c.delivery_note ? `<p class="s">Note: ${esc(c.delivery_note)}</p>` : ''}</div>
        <div class="card"><p class="k">Level credit</p><p class="v num">${rupee(r.credit)}</p><p class="s">Used automatically on the next plan</p></div>
        <div class="card"><p class="k">Manager</p><p class="s" style="color:var(--ink)">${esc(c.manager || 'Not linked')}</p></div>
      </div></div>`;
  }
  WIRES.customers = (id) => {
    if (!id) return;
    on('[data-a=mode]', async (b) => {
      const f = await ask({ title: 'Switch how this customer buys', text: 'Only to fix a mistake. Switching to Direct ends their levels.', fields: [{ name: 'mode', label: 'Mode', type: 'select', options: [['direct', 'Direct Delivery'], ['benefits', 'JalLink Benefits']] }], ok: 'Switch' });
      if (f) act(b, () => api('POST', `/admin/customers/${id}/mode`, f), 'Mode switched.');
    });
    on('[data-a=pause]', async (b) => {
      const f = await ask({ title: 'Give pause days back', text: 'Lets the customer pause more days on the running plan.', fields: [{ name: 'days', label: 'Days', type: 'number', value: 3, required: true }], ok: 'Give' });
      if (f) act(b, () => api('POST', `/admin/customers/${id}/pause-days`, { days: Number(f.days) }), 'Done.');
    });
    on('[data-a=manager]', async (b) => {
      const m = await api('GET', '/admin/managers');
      const f = await ask({ title: 'Link a JalLink manager', fields: [{ name: 'managerId', label: 'Manager', type: 'select', options: [['', 'No manager'], ...m.managers.filter((x) => x.active).map((x) => [x.id, x.name])] }], ok: 'Link' });
      if (f) act(b, () => api('POST', `/admin/users/${id}/manager`, { managerId: f.managerId || null }), 'Manager linked.');
    });
    on('[data-a=address]', async (b) => {
      const f = await ask({ title: 'Change address', text: 'Paste the map position from Google Maps (long-press the home, copy “lat, lng”). If the current partner doesn’t deliver there, choose a new one.', ok: 'Save address', fields: [
        { name: 'pos', label: 'Map position (lat, lng)', placeholder: '21.1959, 72.7933', required: true }, { name: 'flat', label: 'Flat / house' }, { name: 'society', label: 'Society / building' },
        { name: 'road', label: 'Street / road' }, { name: 'landmark', label: 'Landmark' }, { name: 'area', label: 'Area' }, { name: 'pincode', label: 'Pincode' }, { name: 'deliveryNote', label: 'Note for the partner' }, { name: 'floor', label: 'Floor', type: 'number' },
        { name: 'hasLift', label: 'Lift', type: 'select', options: [['', 'Keep as is'], ['true', 'Has lift'], ['false', 'No lift']] }] });
      if (!f) return;
      const [lat, lng] = f.pos.split(',').map((x) => Number(x.trim()));
      const body = { ...f, lat, lng, floor: f.floor === '' ? null : Number(f.floor), hasLift: f.hasLift === '' ? null : f.hasLift === 'true' };
      try { const r = await api('POST', `/admin/customers/${id}/address`, body); toast(r.note); render(); }
      catch (e) {
        if (e.code !== 'need_partner') return toast(e.message, true);
        const all = await api('GET', '/admin/partners?status=approved');
        const g = await ask({ title: 'Choose a new partner', text: e.message, fields: [{ name: 'toPartner', label: 'Partner', type: 'select', options: all.partners.map((p) => [p.id, p.business_name]) }], ok: 'Move plan' });
        if (g) act(b, async () => { const r = await api('POST', `/admin/customers/${id}/address`, { ...body, toPartner: g.toPartner }); toast(r.note); });
      }
    });
  };

  // ---- Disputes
  VIEWS.disputes = async () => {
    const r = await api('GET', '/admin/disputes' + (state.allDisputes ? '?all=1' : ''));
    const reply = { will_deliver: 'Partner will bring it today', did_deliver: 'Partner says he delivered' };
    return head('Not received', 'Payment for these bottles is on hold until decided', `<label class="row muted"><input type="checkbox" id="allD" ${state.allDisputes ? 'checked' : ''}> Show decided ones</label>`) +
      table(['Customer', 'Partner', 'Delivery', 'What happened', ''], r.disputes.map((d) => `<tr>
        <td><b>${esc(d.customer)}</b><small>${phone(d.customer_phone)}</small></td><td>${esc(d.partner)}</td>
        <td>${d.bottles} bottle${d.bottles > 1 ? 's' : ''} · ${dt(d.date, false)}<small>Marked ${dt(d.delivered_at)}${d.lat ? ` · <a href="https://www.google.com/maps?q=${d.lat},${d.lng}" target="_blank" rel="noopener">GPS</a>` : ''}</small></td>
        <td>${esc(reply[d.partner_reply] || 'No reply from the partner yet')}<small>Reported ${dt(d.created_at)}</small></td>
        <td>${d.status === 'open' && me.can.disputes ? `<div class="row"><button class="btn p" data-v="customer" data-id="${d.id}">Customer is right</button><button class="btn" data-v="partner" data-id="${d.id}">Partner is right</button></div>` : st(d.status)}</td></tr>`), 'No open reports.') +
      `<div class="note">Customer is right: the bottle goes back to the plan, the end date moves a day and the partner isn’t paid for it. Partner is right: the payment is released. If the partner promised to bring it and hasn’t by 9 PM, the customer is right automatically. 3 decisions for the customer in 30 days flags the partner.</div>`;
  };
  WIRES.disputes = () => {
    const cb = $('#allD', main); if (cb) cb.onchange = () => { state.allDisputes = cb.checked; render(); };
    on('[data-v]', (b, d) => act(b, () => api('POST', `/admin/disputes/${d.id}/resolve`, { verdict: d.v }), 'Decided. Both sides have been told.'));
  };

  // ---- Money
  VIEWS.money = async () => {
    const tab = state.moneyTab;
    let body;
    if (tab === 'withdrawals') {
      const r = await api('GET', '/admin/withdrawals' + (state.allW ? '?all=1' : ''));
      body = (r.payouts === 'manual' ? '<div class="note">Payouts are manual until RazorpayX is connected: open the bank details, send the money from your bank, then enter the UTR.</div>' : '') +
        table(['Partner', 'Amount', 'Bank', 'Asked', ''], r.withdrawals.map((w) => `<tr><td><b>${esc(w.business_name)}</b><small>${esc(w.code)}</small></td><td class="num"><b>${rupee(w.amount)}</b></td>
          <td>${esc(w.bank_holder || '—')}<small>••${esc(w.bank_last4 || '')} · ${esc(w.bank_ifsc || '')}</small></td><td>${dt(w.requested_at)}</td>
          <td>${w.status === 'requested' ? `<div class="row"><button class="btn" data-bank="${w.id}">Bank details</button><button class="btn p" data-sent="${w.id}">Mark sent</button><button class="btn red" data-fail="${w.id}">Failed</button></div>` : st(w.status) + (w.utr ? `<small>UTR ${esc(w.utr)}</small>` : '')}</td></tr>`), 'No withdrawals waiting.') +
        `<label class="row muted"><input type="checkbox" id="allW" ${state.allW ? 'checked' : ''}> Show sent and failed</label>`;
    } else {
      const r = await api('GET', '/admin/payments');
      body = table(['Customer', 'For', 'Amount', 'Split', 'Status', 'When'], r.payments.map((p) => `<tr><td><b>${esc(p.name || '—')}</b><small>${phone(p.phone)}</small></td>
        <td>${p.plan_id ? 'Plan' : 'Bulk order'} · ${esc(p.business_name || '')}</td><td class="num"><b>${rupee(p.amount)}</b></td>
        <td class="num"><small>Partner ${rupee(p.base)} · extra ${rupee(p.extra)} · fee ${rupee(p.fee)}${p.credit_used ? ' · credit −' + rupee(p.credit_used) : ''}</small></td><td>${st(p.status)}</td><td>${dt(p.created_at)}</td></tr>`), 'No payments yet.');
    }
    return head('Money', 'Partner withdrawals and customer payments') + `<div>${seg([['withdrawals', 'Withdrawals'], ['payments', 'Customer payments']], tab, 'moneyTab')}</div>` + body;
  };
  WIRES.money = () => {
    wireSeg();
    const cb = $('#allW', main); if (cb) cb.onchange = () => { state.allW = cb.checked; render(); };
    on('[data-bank]', async (b, d) => {
      try { const k = await api('GET', `/admin/withdrawals/${d.bank}/bank`); await ask({ title: 'Bank details', text: `<b>${esc(k.holder)}</b><br>Account <b class="num">${esc(k.account)}</b><br>IFSC <b>${esc(k.ifsc)}</b><br><br>Viewing this is recorded in the log.`, ok: 'Done' }); }
      catch (e) { toast(e.message, true); }
    });
    on('[data-sent]', async (b, d) => {
      const f = await ask({ title: 'Mark as sent', fields: [{ name: 'utr', label: 'Bank reference (UTR)', required: true }], ok: 'Mark sent' });
      if (f) act(b, () => api('POST', `/admin/withdrawals/${d.sent}/sent`, f), 'Marked sent. The partner has been told.');
    });
    on('[data-fail]', async (b, d) => {
      const f = await ask({ title: 'Transfer failed?', text: 'The money goes back to the partner’s wallet.', fields: [{ name: 'note', label: 'What went wrong', type: 'textarea' }], ok: 'Mark failed', danger: true });
      if (f) act(b, () => api('POST', `/admin/withdrawals/${d.fail}/failed`, f), 'Returned to the wallet.');
    });
  };

  // ---- Stages and referrals
  VIEWS.stages = async () => {
    const r = await api('GET', '/admin/stages');
    return head('Stages and referrals', 'Bonuses go to the owner’s wallet') +
      '<h2>Stages reached</h2>' + table(['Partner', 'Reached', 'Lifetime bottles', 'Reward', ''], r.events.map((e) => `<tr><td><b>${esc(e.business_name)}</b><small>${esc(e.name)} · ${phone(e.phone)}</small></td>
        <td>${esc(cap(e.stage))}<small>${dt(e.created_at)}</small></td><td class="num">${Number(e.bottles || 0).toLocaleString('en-IN')}</td><td>${e.reward ? rupee(e.reward) : 'Mediclaim or school fees, arranged by JalLink'}</td>
        <td>${['to_approve', 'to_pay', 'to_arrange'].includes(e.status) && me.can.stages ? `<button class="btn p" data-stage="${e.id}">${e.reward > 0 ? 'Approve and pay ' + rupee(e.reward) : 'Approve and arrange' + (e.choice ? ' (' + esc(e.choice === 'school' ? 'school fees' : 'mediclaim') + ')' : '')}</button>` : st(e.status)}</td></tr>`), 'No stages reached yet.') +
      '<h2>Partner referrals</h2>' + table(['New partner', 'Referred by', 'Status', ''], r.referrals.map((x) => `<tr><td>${esc(x.referred)}</td><td>${esc(x.referrer)}<small>${esc(x.by_name)}</small></td><td>${st(x.status)}</td>
        <td>${x.status === 'qualified' && me.can.stages ? `<button class="btn p" data-ref="${x.id}">Pay bonus</button>` : ''}</td></tr>`), 'No referrals yet.');
  };
  WIRES.stages = () => {
    on('[data-stage]', (b, d) => act(b, () => api('POST', `/admin/stages/${d.stage}/done`), 'Done. The partner has been told.'));
    on('[data-ref]', (b, d) => act(b, () => api('POST', `/admin/referrals/${d.ref}/pay`), 'Bonus added to the wallet.'));
  };

  // ---- Managers
  VIEWS.managers = async (id) => {
    const r = await api('GET', '/admin/managers');
    if (id) {
      const m = r.managers.find((x) => x.id === id); const u = await api('GET', `/admin/managers/${id}/users`);
      return `<p style="margin:0"><a href="#/managers">← Managers</a></p>` + head(esc(m?.name || 'Manager'), `${phone(m?.phone)} · ${esc(m?.hours || '')}`) +
        table(['Person', 'Type', 'Linked', 'How'], u.users.map((x) => `<tr><td><b>${esc(x.name || '—')}</b><small>${phone(x.phone)}</small></td><td>${x.partner ? 'Partner' : 'Customer'}</td><td>${dt(x.manager_linked_at)}</td><td>${x.manager_linked_by === 'admin' ? 'Linked by admin' : 'Entered by the user'}</td></tr>`), 'No one linked yet.');
    }
    return head('Managers', 'Who brought in whom, for your team’s bonuses', me.can.managers ? '<button class="btn p" data-a="add">Add manager</button>' : '') +
      table(['Manager', 'Phone', 'Customers', 'Partners', 'Linked this month', ''], r.managers.map((m) => `<tr class="click" data-go="#/managers/${m.id}"><td><b>${esc(m.name)}</b><small>${esc(m.hours || '')}</small></td><td>${phone(m.phone)}</td>
        <td class="num">${m.customers}</td><td class="num">${m.partners}</td><td class="num">${m.this_month}</td><td>${m.active ? '' : chip('Off', 'grey')}${me.can.managers ? ` <button class="btn" data-edit="${m.id}">Edit</button>` : ''}</td></tr>`), 'Add your first manager. Customers and partners can then link them by phone number.');
  };
  WIRES.managers = (id) => {
    if (id) return;
    on('[data-a=add]', async (b) => {
      const f = await ask({ title: 'Add manager', fields: [{ name: 'name', label: 'Name', required: true }, { name: 'phone', label: 'Mobile number', required: true }, { name: 'hours', label: 'Hours shown in the apps', value: 'Mon–Sat, 9 AM – 7 PM' }], ok: 'Add' });
      if (f) act(b, () => api('POST', '/admin/managers', f), 'Manager added.');
    });
    on('[data-edit]', async (b, d) => {
      const f = await ask({ title: 'Edit manager', fields: [{ name: 'name', label: 'Name' }, { name: 'hours', label: 'Hours' }, { name: 'active', label: 'Status', type: 'select', options: [['true', 'Active'], ['false', 'Off (can’t be linked)']] }], ok: 'Save' });
      if (f) act(b, () => api('PUT', '/admin/managers/' + d.edit, { name: f.name || null, hours: f.hours || null, active: f.active === 'true' }), 'Saved.');
    });
  };

  // ---- Support
  VIEWS.support = async () => {
    const r = await api('GET', '/admin/support');
    return head('Support requests', 'From the Help screen in the app') +
      table(['Who', 'Kind', 'Message', 'When', ''], r.items.map((s) => `<tr><td><b>${esc(s.name || '—')}</b><small>${phone(s.phone)}</small></td><td>${esc(cap(s.kind))}</td><td>${esc(s.message)}</td><td>${dt(s.created_at)}</td>
        <td>${s.status === 'open' && me.can.support ? `<button class="btn" data-close="${s.id}">Close</button>` : st(s.status === 'closed' ? 'closed_s' : s.status)}</td></tr>`), 'No support requests.');
  };
  WIRES.support = () => on('[data-close]', (b, d) => act(b, () => api('POST', `/admin/support/${d.close}/close`), 'Closed.'));

  // ---- Settings: every number the apps use, edited in place
  const GROUPS = { business: 'Business details (shown on the website)', plans: 'Plans', money: 'Money', levels: 'Levels and reports', partners: 'Partners', stages: 'Partner stages', switches: 'Switches', app: 'App map', general: 'General' };
  let settingsCache = [];
  const isPaise = (k) => /_paise$/.test(k);
  // Tables and grouped numbers get readable column names; internal codes stay hidden and unchanged.
  const COLS = {
    delivery_slots: [['label', 'Shown as'], ['start', 'Starts'], ['end', 'Ends']],
    stages: [['name', 'Stage'], ['from', 'From bottle'], ['reward_paise', 'Bonus (₹)'], ['benefit', 'Or benefit']],
  };
  const FIELD = { from: 'From', to: 'To', count: 'Reports', days: 'Days', within: 'Within (days)', min_bottles: 'Bottles a day' };
  const isBlock = (v) => v && typeof v === 'object' && !(Array.isArray(v) && (v.every((x) => typeof x === 'number') || v.every((x) => typeof x === 'string')));
  function settingInput(s) {
    const v = s.value, k = s.key, L = esc(s.label);
    if (typeof v === 'boolean') return `<input type="checkbox" class="switch" data-k="${k}" ${v ? 'checked' : ''} aria-label="${L}">`;
    if (typeof v === 'number') return `<span class="row">${isPaise(k) ? '₹' : ''}<input type="number" min="0" step="${isPaise(k) ? '0.01' : '1'}" data-k="${k}" value="${isPaise(k) ? v / 100 : v}" aria-label="${L}"></span>`;
    if (typeof v === 'string') return `<input type="text" data-k="${k}" value="${esc(v)}" aria-label="${L}">`;
    if (Array.isArray(v) && v.every((x) => typeof x === 'number')) return `<input type="text" data-k="${k}" data-kind="nums" value="${v.join(', ')}" aria-label="${L}">`;
    if (Array.isArray(v) && v.every((x) => typeof x === 'string')) return `<input type="text" data-k="${k}" data-kind="words" value="${esc(v.join(', '))}" aria-label="${L}" placeholder="Surat, Vadodara">`;
    if (Array.isArray(v)) {
      const cols = COLS[k] || [...new Set(v.flatMap((o) => Object.keys(o)))].map((x) => [x, cap(x)]);
      return `<table class="subtbl" data-k="${k}" data-kind="rows"><tr>${cols.map(([, t]) => `<td class="muted">${esc(t)}</td>`).join('')}</tr>${v.map((o) => `<tr>${cols.map(([x, t]) => `<td><input data-f="${x}" aria-label="${esc(t)}" value="${esc(isPaise(x) ? (o[x] ?? 0) / 100 : o[x] ?? '')}"></td>`).join('')}</tr>`).join('')}</table>`;
    }
    return `<table class="subtbl" data-k="${k}" data-kind="obj"><tr>${Object.entries(v).sort(([a], [z]) => Object.keys(FIELD).indexOf(a) - Object.keys(FIELD).indexOf(z)).map(([x, y]) => `<td><label class="field"><span>${esc(FIELD[x] || cap(x))}</span><input data-f="${x}" value="${esc(y)}"></label></td>`).join('')}</tr></table>`;
  }
  VIEWS.settings = async () => {
    const r = await api('GET', '/admin/settings');
    settingsCache = r.settings;
    const by = {};
    r.settings.forEach((s) => (by[s.grp] = by[s.grp] || []).push(s));
    return head('Settings', 'Every number the apps use. Changes apply within a minute and are logged.', me.can.settings ? '<button class="btn p" id="saveSet" disabled>Save changes</button>' : '') +
      `<div class="grid3">${Object.keys(by).sort((a, z) => Object.keys(GROUPS).indexOf(a) - Object.keys(GROUPS).indexOf(z)).map((g) => `<div class="card"><h3 style="margin-bottom:6px">${GROUPS[g] || cap(g)}</h3>
        ${by[g].map((s) => isBlock(s.value) ? `<div class="set block"><label>${esc(s.label || s.key)}</label>${settingInput(s)}</div>` : `<div class="set"><label>${esc(s.label || s.key)}</label><div>${settingInput(s)}</div></div>`).join('')}</div>`).join('')}</div>`;
  };
  function readSetting(s) {
    const el = main.querySelector(`[data-k="${s.key}"]`); if (!el) return s.value;
    const v = s.value;
    if (typeof v === 'boolean') return el.checked;
    if (typeof v === 'number') { const n = Number(el.value); return isPaise(s.key) ? Math.round(n * 100) : n; }
    if (typeof v === 'string') return el.value;
    if (el.dataset.kind === 'nums') return el.value.split(',').map((x) => Number(x.trim())).filter((x) => x > 0);
    if (el.dataset.kind === 'words') return el.value.split(',').map((x) => x.trim()).filter(Boolean);
    const conv = (x, old, raw) => (typeof old === 'number' || isPaise(x) ? (isPaise(x) ? Math.round(Number(raw) * 100) : Number(raw)) : raw);
    if (el.dataset.kind === 'rows') return [...el.querySelectorAll('tr')].slice(1).map((tr, i) => {
      const o = { ...v[i] };
      tr.querySelectorAll('input').forEach((inp) => { const f = inp.dataset.f; if (inp.value === '' && o[f] === undefined) return; o[f] = conv(f, v[i]?.[f], inp.value); if (o[f] === '') delete o[f]; });
      return o;
    });
    if (el.dataset.kind === 'obj') { const o = { ...v }; el.querySelectorAll('input').forEach((inp) => (o[inp.dataset.f] = conv(inp.dataset.f, v[inp.dataset.f], inp.value))); return o; }
    return v;
  }
  WIRES.settings = () => {
    const btn = $('#saveSet', main); if (!btn) { main.querySelectorAll('input').forEach((i) => (i.disabled = true)); return; }
    const changes = () => Object.fromEntries(settingsCache.map((s) => [s.key, readSetting(s)]).filter(([k, v]) => JSON.stringify(v) !== JSON.stringify(settingsCache.find((s) => s.key === k).value)));
    main.oninput = main.onchange = () => { const c = changes(); btn.disabled = !Object.keys(c).length; btn.textContent = Object.keys(c).length ? `Save ${Object.keys(c).length} change${Object.keys(c).length > 1 ? 's' : ''}` : 'Save changes'; };
    btn.onclick = () => act(btn, () => api('PUT', '/admin/settings', { changes: changes() }), 'Saved. The apps use the new values within a minute.');
  };

  // ---- Admin users and the log
  VIEWS.admins = async () => {
    const tab = state.adminTab;
    const ROLE = { owner: 'Owner: everything', operations: 'Operations: partners, customers, disputes, moves, support', finance: 'Finance: money, withdrawals, bonuses', manager: 'Manager: can view, read only' };
    let body;
    if (tab === 'people') {
      const r = await api('GET', '/admin/admins');
      body = table(['Person', 'Role', 'Last active', ''], r.admins.map((a) => `<tr><td><b>${esc(a.name)}</b><small>${phone(a.phone)}</small></td><td>${esc(ROLE[a.role])}</td><td>${dt(a.last_seen)}</td>
        <td>${a.active ? '' : chip('Off', 'grey')} <button class="btn" data-edit="${a.id}" data-name="${esc(a.name)}" data-role="${a.role}" data-active="${a.active}">Change</button></td></tr>`));
    } else {
      const r = await api('GET', '/admin/audit');
      body = table(['When', 'Who', 'What', 'Details'], r.log.map((l) => `<tr><td>${dt(l.at)}</td><td>${esc(l.name || '—')}</td><td>${esc(cap(l.action))}<small>${esc(l.entity || '')}</small></td><td class="audit-detail">${auditText(l)}</td></tr>`), 'Nothing logged yet.');
    }
    return head('Admin users', 'Each person signs in with their own mobile number', tab === 'people' ? '<button class="btn p" data-a="invite">Add person</button>' : '') + `<div>${seg([['people', 'People and roles'], ['log', 'Change log']], tab, 'adminTab')}</div>` + body;
  };
  function auditText(l) {
    const d = l.detail || {};
    const show = (v) => (typeof v === 'object' && v !== null ? JSON.stringify(v) : String(v));
    if ('from' in d && 'to' in d && l.entity === 'setting') return `<b>${esc(l.entity_id)}</b>: ${esc(show(d.from))} → ${esc(show(d.to))}`;
    const parts = Object.entries(d).filter(([, v]) => v !== null && v !== undefined && v !== '').map(([k, v]) => `${esc(cap(k))}: ${esc(show(v))}`);
    return parts.join(' · ') || '—';
  }
  WIRES.admins = () => {
    wireSeg();
    const roles = [['operations', 'Operations'], ['finance', 'Finance'], ['manager', 'Manager (read only)'], ['owner', 'Owner (everything)']];
    on('[data-a=invite]', async (b) => {
      const f = await ask({ title: 'Add a person', text: 'They sign in at this address with their mobile number.', fields: [{ name: 'name', label: 'Name', required: true }, { name: 'phone', label: 'Mobile number', required: true }, { name: 'role', label: 'Role', type: 'select', options: roles }], ok: 'Add' });
      if (f) act(b, () => api('POST', '/admin/admins', f), 'Added.');
    });
    on('[data-edit]', async (b, d) => {
      const f = await ask({ title: 'Change access', fields: [{ name: 'name', label: 'Name', value: d.name, required: true }, { name: 'role', label: 'Role', type: 'select', options: roles, value: d.role }, { name: 'active', label: 'Sign-in', type: 'select', options: [['true', 'Can sign in'], ['false', 'Turned off']], value: d.active }], ok: 'Save' });
      if (f) act(b, () => api('PUT', '/admin/admins/' + d.edit, { name: f.name, role: f.role, active: f.active === 'true' }), 'Saved.');
    });
  };

  // ================================================================== 31 Dec 2026 screens
  Object.assign(STATUS, { warning: ['Warning', 'warn'], penalty: ['Penalty', 'bad'], dismissed: ['No action', 'grey'], verified: ['Verified', 'ok'], rejected: ['Rejected', 'bad'],
    removed: ['Removed', 'grey'], to_approve: ['To check', 'warn'], resolved: ['Resolved', 'grey'], not_tempo: ['Not a tempo', 'grey'] });
  const NOTICE = { not_received: 'Not received', gps_away: 'Confirmed away from customer', no_delivery: 'No delivery', complaint: 'Complaint' };
  // Private files (documents) need the admin token, so they open as a blob.
  async function openFile(url) {
    const r = await fetch(API + url, { headers: { authorization: 'Bearer ' + token } });
    if (!r.ok) return toast('Could not open the file.', true);
    window.open(URL.createObjectURL(await r.blob()), '_blank', 'noopener');
  }
  async function upload(file, path = '/admin/files') {
    const data = await new Promise((res, rej) => { const fr = new FileReader(); fr.onload = () => res(String(fr.result).split(',')[1]); fr.onerror = rej; fr.readAsDataURL(file); });
    return api('POST', path, { purpose: 'banner', mime: file.type, data });
  }

  // ---- Notices: complaints with proof, the partner explains in 24 h, then warning or penalty
  state.noticeTab = 'open';
  VIEWS.notices = async () => {
    const r = await api('GET', '/admin/notices' + (state.noticeTab === 'all' ? '' : '?status=open'));
    return head('Notices', 'First proven notice in 3 months is a warning; then ₹500 each. Two penalties in a month: 2 days suspended.', me.can.partners ? '<button class="btn p" data-a="raise">Raise a notice</button>' : '') +
      seg([['open', 'Open'], ['all', 'All']], state.noticeTab, 'noticeTab') +
      table(['Partner', 'What', 'Proof', 'Partner says', 'Status', ''], r.items.map((n) => `<tr><td><b>${esc(n.business_name)}</b><small>${esc(n.code)}</small></td>
        <td>${esc(NOTICE[n.kind] || n.kind)}<small>${dt(n.created_at)}${n.away_m ? ` · ${n.away_m} m away` : ''}</small></td><td>${esc(n.details || '—')}</td>
        <td>${n.explanation ? esc(n.explanation) : `<span class="muted">Until ${dt(n.explain_by)}</span>`}</td><td>${st(n.status)}${n.amount ? `<small>${rupee(n.amount)}</small>` : ''}</td>
        <td>${n.status === 'open' && me.can.partners ? `<button class="btn red" data-proven="${n.id}" data-next="${n.next}">Proven (${n.next === 'penalty' ? '₹500' : 'warning'})</button> <button class="btn" data-dismiss="${n.id}">No action</button>` : ''}</td></tr>`), 'No notices.');
  };
  WIRES.notices = () => {
    wireSeg();
    on('[data-a=raise]', async (b) => {
      const f = await ask({ title: 'Raise a notice', text: 'The partner is told at once and has 24 hours to explain.', fields: [
        { name: 'partnerId', label: 'Partner code (JL-P0001)', required: true },
        { name: 'kind', label: 'What happened', type: 'select', options: Object.entries(NOTICE) },
        { name: 'details', label: 'Details and proof (photos, call record, GPS)', type: 'textarea' }], ok: 'Send to partner' });
      if (f) act(b, () => api('POST', '/admin/notices', f), 'Notice sent.');
    });
    on('[data-proven]', async (b, d) => { if (confirm(d.next === 'penalty' ? '₹500 will be taken from the partner’s wallet. Continue?' : 'Give a warning?')) act(b, () => api('POST', `/admin/notices/${d.proven}/decide`, { decision: 'proven' }), 'Done.'); });
    on('[data-dismiss]', (b, d) => act(b, () => api('POST', `/admin/notices/${d.dismiss}/decide`, { decision: 'dismiss' }), 'Closed.'));
  };

  // ---- Documents and bank changes
  state.docTab = 'pending';
  const DOCN = { vehicle: 'Vehicle photo', rc: 'Vehicle RC', licence: 'Driving licence', aadhaar: 'Aadhaar', pan: 'PAN', gst: 'GST', light_bill: 'Light bill' };
  VIEWS.documents = async () => {
    const r = await api('GET', '/admin/documents' + (state.docTab === 'all' ? '' : '?status=pending'));
    const b = me.can.money ? await api('GET', '/admin/bank-changes') : { items: [] };
    return head('Documents', 'Partners go live after the 7 documents are checked.') + seg([['pending', 'To check'], ['all', 'All']], state.docTab, 'docTab') +
      table(['Partner', 'Document', 'Number', 'Uploaded', 'Status', ''], r.items.map((x) => `<tr><td><b>${esc(x.business_name)}</b><small>${esc(x.code)}${x.vehicle ? ' · ' + esc(cap(x.vehicle)) : ''}</small></td>
        <td>${esc(DOCN[x.kind])}</td><td>${x.number_last4 ? `•••• ${esc(x.number_last4)} <button class="btn" data-num="${x.partner_id}" data-kind="${x.kind}">Show</button>` : '—'}</td><td>${dt(x.updated_at)}</td>
        <td>${st(x.status)}${x.reason ? `<small>${esc(x.reason)}</small>` : ''}</td>
        <td><button class="btn" data-file="/files/${x.file}">Open</button> ${x.status === 'pending' && me.can.partners ? `<button class="btn p" data-ok="${x.partner_id}" data-kind="${x.kind}">Verify</button> <button class="btn red" data-no="${x.partner_id}" data-kind="${x.kind}">Reject</button>` : ''}</td></tr>`), 'Nothing to check.') +
      (me.can.money ? '<h2>Bank account changes</h2>' + table(['Partner', 'Old', 'New', 'Asked', ''], b.items.map((x) => `<tr><td><b>${esc(x.business_name)}</b><small>${esc(x.code)}</small></td>
        <td>${esc(x.old_holder || '—')}<small>•••• ${esc(x.old_last4 || '—')}</small></td><td>${esc(x.holder)}<small>•••• ${esc(x.last4)} · ${esc(x.ifsc)}</small></td><td>${dt(x.created_at)}</td>
        <td>${x.status === 'requested' ? `<button class="btn p" data-bank="${x.id}" data-d="approve">Approve</button> <button class="btn red" data-bank="${x.id}" data-d="reject">Reject</button>` : st(x.status)}</td></tr>`), 'No bank changes.') : '');
  };
  WIRES.documents = () => {
    wireSeg();
    on('[data-file]', (b, d) => openFile(d.file));
    on('[data-num]', async (b, d) => { try { const r = await api('GET', `/admin/documents/${d.num}/${d.kind}/number`); b.replaceWith(document.createTextNode(r.number)); } catch (e) { toast(e.message, true); } });
    on('[data-ok]', (b, d) => act(b, () => api('POST', `/admin/documents/${d.ok}/${d.kind}`, { decision: 'verify' }), 'Verified.'));
    on('[data-no]', async (b, d) => { const f = await ask({ title: 'Reject document', fields: [{ name: 'reason', label: 'What is wrong (the partner sees this)', required: true, placeholder: 'Photo is blurry' }], ok: 'Reject', danger: true }); if (f) act(b, () => api('POST', `/admin/documents/${d.no}/${d.kind}`, { decision: 'reject', reason: f.reason }), 'Rejected.'); });
    on('[data-bank]', (b, d) => act(b, () => api('POST', `/admin/bank-changes/${d.bank}`, { decision: d.d }), 'Done.'));
  };

  // ---- Business Contact listings and reports
  state.bizTab = 'pending';
  VIEWS.business = async () => {
    const r = await api('GET', '/admin/listings' + (state.bizTab === 'all' ? '' : '?status=pending'));
    const cats = Object.fromEntries(r.categories.map((c) => [c.code, c.name]));
    return head('Business Contact', 'Free listings from users. Approve before they show.') + seg([['pending', 'To check'], ['all', 'All']], state.bizTab, 'bizTab') +
      table(['Business', 'Category', 'Area', 'Phone', 'Owner', 'Status', ''], r.items.map((l) => `<tr><td><b>${esc(l.name)}</b><small>${esc(l.address)}</small></td><td>${esc(cats[l.category] || l.category)}</td>
        <td>${esc(l.area)}<small>${esc(l.city)}</small></td><td>${phone(l.phone)}</td><td>${esc(l.owner || '—')}<small>${phone(l.owner_phone)}</small></td>
        <td>${st(l.status)}${l.rating ? `<small>★ ${l.rating}</small>` : ''}${l.open_reports ? `<small class="bad">${l.open_reports} report(s)</small>` : ''}</td>
        <td>${l.photo ? `<button class="btn" data-file="/files/${l.photo}">Photo</button> ` : ''}${me.can.customers ? (l.status === 'approved' ? `<button class="btn" data-biz="${l.id}" data-d="suspend">Pause</button> <button class="btn red" data-biz="${l.id}" data-d="remove">Remove</button>`
          : l.status === 'removed' ? '' : `<button class="btn p" data-biz="${l.id}" data-d="approve">Approve</button> <button class="btn red" data-biz="${l.id}" data-d="reject">Reject</button>`) : ''}</td></tr>`), 'Nothing to check.') +
      '<h2>Reports from users</h2>' + table(['Business', 'Report', 'By', 'When', ''], r.reports.map((x) => `<tr><td>${esc(x.listing)}</td><td>${x.reason === 'wrong_number' ? 'Wrong number' : 'Closed down'}${x.note ? `<small>${esc(x.note)}</small>` : ''}</td>
        <td>${esc(x.by_name || '—')}</td><td>${dt(x.created_at)}</td><td><button class="btn" data-rep="${x.id}">Resolved</button></td></tr>`), 'No reports.');
  };
  WIRES.business = () => {
    wireSeg();
    on('[data-file]', (b, d) => window.open(API + d.file, '_blank', 'noopener'));
    on('[data-biz]', async (b, d) => {
      let reason = null;
      if (d.d === 'reject' || d.d === 'suspend' || d.d === 'remove') { const f = await ask({ title: 'Reason', fields: [{ name: 'reason', label: 'The owner sees this', required: true }], ok: 'Save', danger: true }); if (!f) return; reason = f.reason; }
      act(b, () => api('POST', `/admin/listings/${d.biz}`, { decision: d.d, reason }), 'Saved.');
    });
    on('[data-rep]', (b, d) => act(b, () => api('POST', `/admin/biz-reports/${d.rep}/resolve`), 'Resolved.'));
  };

  // ---- Banners: Home ads (change every 4 seconds, marked "Ad") and Business Contact info
  VIEWS.banners = async () => {
    const r = await api('GET', '/admin/banners');
    return head('Ads and banners', 'Home ads show in the customer app with an “Ad” label.', me.can.settings ? '<button class="btn p" data-a="add">Add banner</button>' : '') +
      table(['Where', 'Title', 'Link', 'Dates', 'Taps', ''], r.items.map((x) => `<tr><td>${x.place === 'home_ad' ? 'Home ad' : 'Business info'}</td>
        <td>${x.image ? `<img src="${esc(x.image.startsWith('/') ? API + x.image : x.image)}" alt="" style="height:36px;border-radius:6px;vertical-align:middle;margin-right:8px">` : ''}<b>${esc(x.title)}</b><small>${esc(x.subtitle || '')}</small></td>
        <td>${x.link ? `<a href="${esc(x.link)}" target="_blank" rel="noopener">${esc(x.link.replace(/^https:\/\//, '').slice(0, 30))}</a>` : '—'}</td><td>${x.starts_on ? dt(x.starts_on, false) : 'Now'} – ${x.ends_on ? dt(x.ends_on, false) : 'no end'}</td>
        <td>${x.clicks}</td><td>${x.active ? chip('On', 'ok') : chip('Off', 'grey')} ${me.can.settings && x.active ? `<button class="btn" data-off="${x.id}">Turn off</button>` : ''}</td></tr>`), 'No banners yet.');
  };
  WIRES.banners = () => {
    on('[data-a=add]', async (b) => {
      const f = await ask({ title: 'Add banner', fields: [
        { name: 'place', label: 'Where', type: 'select', options: [['home_ad', 'Home ad (customer Home)'], ['biz_info', 'Business Contact info']] },
        { name: 'title', label: 'Title', required: true }, { name: 'subtitle', label: 'Line under the title' },
        { name: 'image', label: 'Image', type: 'file' }, { name: 'link', label: 'Link on tap (https://…)', placeholder: 'https://' },
        { name: 'startsOn', label: 'From', type: 'date' }, { name: 'endsOn', label: 'Until', type: 'date' }], ok: 'Add' });
      if (!f) return;
      act(b, async () => {
        let image = null;
        if (f.image && f.image.size) image = (await upload(f.image)).url;
        await api('POST', '/admin/banners', { ...f, image, link: f.link || null });
      }, 'Added.');
    });
    on('[data-off]', (b, d) => act(b, () => api('DELETE', '/admin/banners/' + d.off), 'Turned off.'));
  };

  // ---- Help tickets with replies (replaces the plain support list)
  VIEWS.support = async (id) => {
    if (id) {
      const s = await api('GET', '/admin/tickets/' + id);
      return head(esc(s.code || 'Request'), `${esc(s.name || '—')} · ${phone(s.phone)} · ${esc(s.category || cap(s.kind))}`, '<button class="btn" data-go="#/support">Back</button>') +
        `<div class="card"><p>${esc(s.message)}</p><small class="muted">${dt(s.created_at)}</small></div>` +
        s.replies.map((r) => `<div class="card" style="${r.from_admin ? 'border-left:3px solid #0449A0' : ''}"><b>${r.from_admin ? 'JalLink' : esc(s.name || 'Customer')}</b><p>${esc(r.body)}</p><small class="muted">${dt(r.created_at)}</small></div>`).join('') +
        (me.can.support ? `<div class="card"><label class="field"><span>Reply</span><textarea id="rep"></textarea></label><div class="actions"><button class="btn" data-send="${s.id}" data-close="0">Send</button> <button class="btn p" data-send="${s.id}" data-close="1">Send and close</button></div></div>` : '');
    }
    const r = await api('GET', '/admin/support');
    return head('Help requests', 'Tickets from the Help screen. Tap a row to reply.') +
      table(['Ticket', 'Who', 'Topic', 'Message', 'When', ''], r.items.map((s) => `<tr data-go="#/support/${s.id}" style="cursor:pointer"><td><b>${esc(s.code || '—')}</b></td><td><b>${esc(s.name || '—')}</b><small>${phone(s.phone)}</small></td>
        <td>${esc(s.category || cap(s.kind))}</td><td>${esc(String(s.message || '').slice(0, 120))}</td><td>${dt(s.created_at)}</td><td>${st(s.status === 'closed' ? 'closed_s' : s.status)}</td></tr>`), 'No help requests.');
  };
  WIRES.support = () => on('[data-send]', (b, d) => { const v = $('#rep', main).value.trim(); if (!v) return toast('Write a reply.', true); act(b, () => api('POST', `/admin/tickets/${d.send}/reply`, { message: v, close: d.close === '1' }), 'Sent.'); });

  if (token) start(); else showLogin();
})();
