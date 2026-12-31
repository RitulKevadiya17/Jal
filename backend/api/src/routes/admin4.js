'use strict';
// Admin screens for the 31 Dec 2026 features: notices and penalties, partner documents, bank
// changes, Business Contact listings and reports, banners, help-ticket replies, free bottles.
const L = require('../lib');
const ops = require('../ops');
const payouts = require('../services/payouts');
const { bad, notFound, conflict } = L;

module.exports = ({ db, route, core }) => {
  const audit = (t, admin, action, entity, id, detail = {}) => t.query('INSERT INTO audit_log(admin_id, action, entity, entity_id, detail) VALUES ($1,$2,$3,$4,$5)', [admin.id, action, entity, id ? String(id) : null, JSON.stringify(detail)]);
  const text = (v, max) => (v == null ? null : String(v).replace(/\s+/g, ' ').trim().slice(0, max) || null);

  // What waits for an admin, for the dashboard badges.
  route('GET', '/admin/queue', 'admin', async () => (await db.one(`SELECT
      (SELECT count(*)::int FROM notices WHERE status = 'open') AS notices,
      (SELECT count(*)::int FROM partner_documents WHERE status = 'pending') AS documents,
      (SELECT count(*)::int FROM bank_changes WHERE status = 'requested') AS bank,
      (SELECT count(*)::int FROM biz_listings WHERE status = 'pending') AS listings,
      (SELECT count(*)::int FROM biz_reports WHERE status = 'open') AS reports,
      (SELECT count(*)::int FROM support_requests WHERE status = 'open') AS tickets,
      (SELECT count(*)::int FROM stage_events WHERE status = 'to_approve') AS stages`)));

  // ---------------------------------------------------------------- notices
  route('GET', '/admin/notices', 'admin', async ({ query }) => ({
    items: (await db.many(`SELECT n.*, p.business_name, p.code, d.date::text AS ddate, d.away_m, u.name AS customer,
        (SELECT count(*)::int FROM notices x WHERE x.partner_id = n.partner_id AND x.status IN ('warning','penalty') AND x.decided_at > now() - interval '90 days') AS recent
      FROM notices n JOIN partners p ON p.id = n.partner_id LEFT JOIN deliveries d ON d.id = n.delivery_id LEFT JOIN users u ON u.id = n.customer_id
      WHERE ($1::text IS NULL OR n.status = $1) ORDER BY n.status = 'open' DESC, n.created_at DESC LIMIT 200`, [query.status || null]))
      .map((n) => ({ ...n, title: ops.noticeLabel(n.kind), next: n.recent ? 'penalty' : 'warning' })),
  }));
  route('POST', '/admin/notices', 'admin:partners', async ({ admin, body }) => db.tx(async (t) => {
    const kind = ['not_received', 'gps_away', 'no_delivery', 'complaint'].includes(body.kind) ? body.kind : null;
    if (!kind) throw bad('kind');
    const key = String(body.partnerId || '');
    const p = /^[0-9a-f-]{36}$/i.test(key) ? await t.one('SELECT id FROM partners WHERE id = $1', [key]) : await t.one('SELECT id FROM partners WHERE upper(code) = upper($1)', [key]);
    if (!p) throw bad('partner', 'Choose the partner.');
    const details = text(body.details, 1000);
    if (!details) throw bad('details', 'Write what happened and the proof (photos, call record, GPS).');
    const n = await ops.raiseNotice(t, { partnerId: p.id, deliveryId: body.deliveryId || null, customerId: body.customerId || null, kind, details });
    await audit(t, admin, 'notice_raise', 'notice', n.id, { kind });
    return { id: n.id };
  }));
  route('POST', '/admin/notices/:id/decide', 'admin:partners', async ({ admin, params, body }) => db.tx(async (t) => {
    const n = await t.one(`SELECT * FROM notices WHERE id = $1 AND status = 'open' FOR UPDATE`, [params.id]);
    if (!n) throw conflict('closed', 'Already decided.');
    const decision = body.decision === 'dismiss' ? 'dismiss' : body.decision === 'proven' ? 'proven' : null;
    if (!decision) throw bad('decision');
    if (decision === 'proven' && !n.explanation && new Date(n.explain_by) > L.clock.now()) throw conflict('wait', 'The partner still has time to explain.');
    const r = await ops.decideNotice(t, n, decision);
    await t.query('UPDATE notices SET decided_by = $2 WHERE id = $1', [n.id, admin.id]);
    await audit(t, admin, 'notice_' + r.status, 'notice', n.id, r);
    return r;
  }));

  // ---------------------------------------------------------------- documents
  route('GET', '/admin/documents', 'admin', async ({ query }) => ({
    items: await db.many(`SELECT d.partner_id, d.kind, d.number_last4, d.file, d.status, d.reason, d.updated_at, p.business_name, p.code, p.vehicle
      FROM partner_documents d JOIN partners p ON p.id = d.partner_id WHERE ($1::text IS NULL OR d.status = $1) ORDER BY d.status = 'pending' DESC, d.updated_at DESC LIMIT 300`, [query.status || null]),
  }));
  route('POST', '/admin/documents/:partnerId/:kind', 'admin:partners', async ({ admin, params, body }) => db.tx(async (t) => {
    const ok = body.decision === 'verify';
    if (!ok && !text(body.reason, 200)) throw bad('reason', 'Say what is wrong so the partner can fix it.');
    const r = await t.query(`UPDATE partner_documents SET status = $3, reason = $4, checked_at = now() WHERE partner_id = $1 AND kind = $2`,
      [params.partnerId, params.kind, ok ? 'verified' : 'rejected', ok ? null : text(body.reason, 200)]);
    if (!r.rowCount) throw notFound();
    const p = await t.one('SELECT owner_id FROM partners WHERE id = $1', [params.partnerId]);
    if (!ok) await core.notify(t, p.owner_id, 'document', 'Document needs a new upload', `${text(body.reason, 200)}. Open Account → Documents.`, { kind: params.kind });
    await audit(t, admin, ok ? 'document_verify' : 'document_reject', 'partner', params.partnerId, { kind: params.kind });
    return { ok: true };
  }));
  route('GET', '/admin/documents/:partnerId/:kind/number', 'admin:partners', async ({ admin, params }) => {
    const d = await db.one('SELECT number_enc FROM partner_documents WHERE partner_id = $1 AND kind = $2', [params.partnerId, params.kind]);
    if (!d || !d.number_enc) throw notFound();
    await audit(db, admin, 'document_number_view', 'partner', params.partnerId, { kind: params.kind });
    return { number: L.decrypt(d.number_enc) };
  });

  // ---------------------------------------------------------------- bank changes
  route('GET', '/admin/bank-changes', 'admin:money', async () => ({
    items: await db.many(`SELECT b.id, b.holder, b.last4, b.ifsc, b.status, b.created_at, p.business_name, p.code, p.bank_last4 AS old_last4, p.bank_holder AS old_holder
      FROM bank_changes b JOIN partners p ON p.id = b.partner_id ORDER BY b.status = 'requested' DESC, b.created_at DESC LIMIT 100`),
  }));
  route('POST', '/admin/bank-changes/:id', 'admin:money', async ({ admin, params, body }) => db.tx(async (t) => {
    const b = await t.one(`SELECT * FROM bank_changes WHERE id = $1 AND status = 'requested' FOR UPDATE`, [params.id]);
    if (!b) throw conflict('closed', 'Already decided.');
    const p = await t.one('SELECT p.*, u.phone FROM partners p JOIN users u ON u.id = p.owner_id WHERE p.id = $1', [b.partner_id]);
    if (body.decision !== 'approve') {
      await t.query(`UPDATE bank_changes SET status = 'rejected', decided_at = now() WHERE id = $1`, [b.id]);
      await core.notify(t, p.owner_id, 'bank', 'Bank change not approved', 'Your old account stays. Call JalLink support for help.', {});
      await audit(t, admin, 'bank_change_reject', 'partner', p.id);
      return { ok: true };
    }
    const ref = await payouts.fundAccount({ name: b.holder, phone: p.phone, account: L.decrypt(b.account_enc), ifsc: b.ifsc, partnerCode: p.code });
    await t.query(`UPDATE partners SET bank_holder = $2, bank_account_enc = $3, bank_last4 = $4, bank_ifsc = $5, pan_enc = COALESCE($6, pan_enc), payout_ref = $7, bank_verified_at = now() WHERE id = $1`,
      [p.id, b.holder, b.account_enc, b.last4, b.ifsc, b.pan_enc, ref]);
    await t.query(`UPDATE bank_changes SET status = 'approved', decided_at = now() WHERE id = $1`, [b.id]);
    await core.notify(t, p.owner_id, 'bank', 'Bank account changed', `Withdrawals now go to the account ending ${b.last4}.`, {}, { sms: true, smsVars: { var1: b.last4 } });
    await audit(t, admin, 'bank_change_approve', 'partner', p.id, { last4: b.last4 });
    return { ok: true };
  }));

  // ---------------------------------------------------------------- Business Contact
  route('GET', '/admin/listings', 'admin', async ({ query }) => ({
    items: await db.many(`SELECT l.*, u.name AS owner, u.phone AS owner_phone, (SELECT count(*)::int FROM biz_reports r WHERE r.listing_id = l.id AND r.status = 'open') AS open_reports,
        (SELECT round(AVG(stars)::numeric, 1) FROM biz_ratings r WHERE r.listing_id = l.id AND NOT r.hidden) AS rating
      FROM biz_listings l JOIN users u ON u.id = l.owner_id WHERE ($1::text IS NULL OR l.status = $1) ORDER BY l.status = 'pending' DESC, l.created_at DESC LIMIT 300`, [query.status || null]),
    reports: await db.many(`SELECT r.*, l.name AS listing, u.name AS by_name FROM biz_reports r JOIN biz_listings l ON l.id = r.listing_id JOIN users u ON u.id = r.user_id WHERE r.status = 'open' ORDER BY r.created_at DESC LIMIT 100`),
    categories: await db.many('SELECT * FROM biz_categories ORDER BY sort'),
  }));
  route('POST', '/admin/listings/:id', 'admin:customers', async ({ admin, params, body }) => db.tx(async (t) => {
    const to = { approve: 'approved', reject: 'rejected', suspend: 'suspended', remove: 'removed' }[body.decision];
    if (!to) throw bad('decision');
    const reason = text(body.reason, 200);
    if ((to === 'rejected' || to === 'suspended') && !reason) throw bad('reason', 'Say why, so the owner can fix it.');
    const l = await t.one(`UPDATE biz_listings SET status = $2, reason = $3, decided_at = now(), removed_at = CASE WHEN $2 = 'removed' THEN now() END WHERE id = $1 RETURNING owner_id, name`, [params.id, to, reason]);
    if (!l) throw notFound();
    const msg = { approved: ['Your business is live', `${l.name} now shows in Business Contact.`], rejected: ['Business listing not approved', reason], suspended: ['Business listing paused', reason], removed: ['Business listing removed', reason || 'Removed by JalLink.'] }[to];
    await core.notify(t, l.owner_id, 'biz', msg[0], msg[1], { listingId: params.id });
    await audit(t, admin, 'listing_' + to, 'listing', params.id);
    return { ok: true };
  }));
  route('POST', '/admin/biz-reports/:id/resolve', 'admin:customers', async ({ admin, params }) => {
    await db.query(`UPDATE biz_reports SET status = 'resolved' WHERE id = $1`, [params.id]);
    await audit(db, admin, 'biz_report_resolve', 'biz_report', params.id);
    return { ok: true };
  });

  // ---------------------------------------------------------------- banners (home ads, Business Contact info)
  route('GET', '/admin/banners', 'admin', async () => ({ items: await db.many('SELECT * FROM banners ORDER BY place, sort, created_at') }));
  route('POST', '/admin/banners', 'admin:settings', async ({ admin, body }) => {
    const b = bannerIn(body);
    const r = await db.one(`INSERT INTO banners(place, title, subtitle, image, link, sort, active, starts_on, ends_on) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`,
      [b.place, b.title, b.subtitle, b.image, b.link, b.sort, b.active, b.starts, b.ends]);
    await audit(db, admin, 'banner_add', 'banner', r.id);
    return { id: r.id };
  });
  route('PUT', '/admin/banners/:id', 'admin:settings', async ({ admin, params, body }) => {
    const b = bannerIn(body);
    const r = await db.query(`UPDATE banners SET place = $2, title = $3, subtitle = $4, image = $5, link = $6, sort = $7, active = $8, starts_on = $9, ends_on = $10 WHERE id = $1`,
      [params.id, b.place, b.title, b.subtitle, b.image, b.link, b.sort, b.active, b.starts, b.ends]);
    if (!r.rowCount) throw notFound();
    await audit(db, admin, 'banner_edit', 'banner', params.id);
    return { ok: true };
  });
  route('DELETE', '/admin/banners/:id', 'admin:settings', async ({ admin, params }) => {
    await db.query('UPDATE banners SET active = false WHERE id = $1', [params.id]);
    await audit(db, admin, 'banner_off', 'banner', params.id);
    return { ok: true };
  });
  function bannerIn(body) {
    const place = body.place === 'biz_info' ? 'biz_info' : 'home_ad';
    const title = text(body.title, 80);
    if (!title) throw bad('title', 'Enter a title.');
    const link = text(body.link, 300);
    if (link && !/^https:\/\//.test(link)) throw bad('link', 'The link must start with https://');
    const image = text(body.image, 300);
    if (image && !/^(https:\/\/|\/files\/)/.test(image)) throw bad('image', 'Upload an image or give an https:// link.');
    const d = (x) => (x && /^\d{4}-\d{2}-\d{2}$/.test(x) ? x : null);
    return { place, title, subtitle: text(body.subtitle, 160), image, link, sort: Number(body.sort) || 0, active: body.active !== false, starts: d(body.startsOn), ends: d(body.endsOn) };
  }

  // ---------------------------------------------------------------- help tickets
  route('GET', '/admin/tickets/:id', 'admin', async ({ params }) => {
    const s = await db.one(`SELECT s.*, u.name, u.phone FROM support_requests s JOIN users u ON u.id = s.user_id WHERE s.id = $1`, [params.id]);
    if (!s) throw notFound();
    return { ...s, replies: await db.many('SELECT from_admin, body, created_at FROM support_replies WHERE request_id = $1 ORDER BY id', [s.id]) };
  });
  route('POST', '/admin/tickets/:id/reply', 'admin:support', async ({ admin, params, body }) => db.tx(async (t) => {
    const s = await t.one('SELECT id, user_id, code FROM support_requests WHERE id = $1', [params.id]);
    if (!s) throw notFound();
    const msg = text(body.message, 2000);
    if (!msg) throw bad('message');
    await t.query('INSERT INTO support_replies(request_id, from_admin, body) VALUES ($1, true, $2)', [s.id, msg]);
    if (body.close) await t.query(`UPDATE support_requests SET status = 'closed', closed_at = now() WHERE id = $1`, [s.id]);
    await core.notify(t, s.user_id, 'ticket', `Reply on ${s.code || 'your request'}`, msg.slice(0, 140), { ticketId: s.id });
    await audit(t, admin, 'ticket_reply', 'support', s.id);
    return { ok: true };
  }));

  // ---------------------------------------------------------------- free bottles
  route('POST', '/admin/customers/:id/free-bottles', 'admin:customers', async ({ admin, params, body }) => db.tx(async (t) => {
    const n = Math.round(Number(body.delta));
    if (!n || Math.abs(n) > 50) throw bad('delta', 'Give a number from −50 to 50.');
    const note = text(body.note, 200);
    if (!note) throw bad('note', 'Write why.');
    if (n < 0 && (await core.freeBalance(t, params.id)) + n < 0) throw bad('delta', 'The customer doesn’t have that many free bottles.');
    await t.query(`INSERT INTO free_bottles(customer_id, delta, kind, note) VALUES ($1,$2,'adjust',$3)`, [params.id, n, note]);
    await audit(t, admin, 'free_bottles_adjust', 'customer', params.id, { n, note });
    return { balance: await core.freeBalance(t, params.id) };
  }));
};
