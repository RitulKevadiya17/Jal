'use strict';
// Login with a code sent by SMS (test code 1234 until MSG91 is set up).
const crypto = require('crypto');
const L = require('../lib');
const sms = require('../services/sms');

module.exports = ({ db, route, core }) => {
  async function issue(phone, purpose) {
    const recent = await db.one(`SELECT count(*)::int AS n FROM otp_codes WHERE phone = $1 AND created_at > now() - interval '10 minutes'`, [phone]);
    if (recent.n >= 5) throw L.bad('too_many', 'Too many codes asked for. Try again in 10 minutes.');
    const code = sms.live() ? String(crypto.randomInt(1000, 10000)) : sms.TEST_OTP;
    await db.query(`INSERT INTO otp_codes(phone, code_hash, purpose, expires_at) VALUES ($1,$2,$3, now() + interval '10 minutes')`, [phone, L.sha(phone + ':' + code), purpose]);
    await sms.sendOtp(phone, code);
    return { sent: true, test: !sms.live(), length: 4 };
  }
  async function check(phone, code, purpose) {
    const row = await db.one(`SELECT * FROM otp_codes WHERE phone = $1 AND purpose = $2 AND used_at IS NULL ORDER BY created_at DESC LIMIT 1`, [phone, purpose]);
    if (!row || new Date(row.expires_at) < new Date()) throw L.bad('code_expired', 'This code has expired. Ask for a new one.');
    if (row.attempts >= 5) throw L.bad('too_many', 'Too many wrong tries. Ask for a new code.');
    if (row.code_hash !== L.sha(phone + ':' + String(code || '').trim())) {
      await db.query('UPDATE otp_codes SET attempts = attempts + 1 WHERE id = $1', [row.id]);
      throw L.bad('wrong_code', 'That code is not right. Check the SMS and try again.');
    }
    await db.query('UPDATE otp_codes SET used_at = now() WHERE id = $1', [row.id]);
  }

  // Account deletion from the website (Play Store asks for a web link). Same steps as in the app.
  // The answer never says whether a number has an account.
  // What the app needs before sign-in: map tiles (switchable from Admin → Settings → App map).
  route('GET', '/public/app', 'public', async () => {
    const S = await core.settings();
    return { mapTiles: { url: S.map_tile_url, attribution: S.map_attribution, maxZoom: S.map_max_zoom } };
  });

  route('POST', '/public/delete/otp', 'public', async ({ body }) => {
    const phone = L.normPhone(body.phone);
    const u = await db.one(`SELECT id FROM users WHERE phone = $1 AND status <> 'deleted'`, [phone]);
    if (u) await issue(phone, 'delete');
    return { sent: true, test: !sms.live() };
  });
  route('POST', '/public/delete/confirm', 'public', async ({ body }) => {
    const phone = L.normPhone(body.phone);
    if (String(body.confirm || '').trim().toUpperCase() !== 'DELETE') throw L.bad('confirm', 'Type DELETE to confirm.');
    const u = await db.one(`SELECT id FROM users WHERE phone = $1 AND status <> 'deleted'`, [phone]);
    if (!u) throw L.bad('code_expired', 'This code has expired. Ask for a new one.');
    await check(phone, body.code, 'delete');
    const owner = await db.one(`SELECT id FROM partners WHERE owner_id = $1 AND status IN ('pending','approved')`, [u.id]);
    if (owner) {
      await db.query(`INSERT INTO support_requests(user_id, kind, message) VALUES ($1, 'delete_account', 'Asked on the website to delete the account and close the water business.')`, [u.id]);
      return { ok: true, queued: true, message: 'You own a water business, so JalLink will call you to settle your wallet and close it, then delete your account within 7 days.' };
    }
    await db.tx((t) => core.deleteAccount(t, u.id));
    return { ok: true, queued: false, message: 'Your JalLink account has been deleted.' };
  });

  route('POST', '/auth/otp', 'public', async ({ body }) => issue(L.normPhone(body.phone), 'app'));

  // role: customer | partner. A partner login also links a team member the owner added by phone.
  route('POST', '/auth/verify', 'public', async ({ body }) => {
    const phone = L.normPhone(body.phone);
    const role = body.role === 'partner' ? 'partner' : 'customer';
    await check(phone, body.code, 'app');
    const user = await db.tx(async (t) => {
      let u = await t.one('SELECT * FROM users WHERE phone = $1', [phone]);
      if (u && u.status === 'deleted') { await t.query(`UPDATE users SET status = 'active', deleted_at = NULL, name = NULL WHERE id = $1`, [u.id]); u = await t.one('SELECT * FROM users WHERE id = $1', [u.id]); }
      if (!u) u = await t.one('INSERT INTO users(phone, emergency_phone) VALUES ($1, $1) RETURNING *', [phone]);
      if (role === 'partner') {
        const m = await t.one(`SELECT * FROM partner_members WHERE phone = $1 AND status <> 'removed'`, [phone]);
        if (m && !m.user_id) {
          await t.query(`UPDATE partner_members SET user_id = $1, status = 'active' WHERE id = $2`, [u.id, m.id]);
          if (!u.name) await t.query('UPDATE users SET name = $2 WHERE id = $1', [u.id, m.name]);
          // A team member's emergency contact starts as the owner's number.
          const owner = await t.one(`SELECT u.phone FROM partners p JOIN users u ON u.id = p.owner_id WHERE p.id = $1`, [m.partner_id]);
          if (u.emergency_phone === phone && owner) await t.query('UPDATE users SET emergency_phone = $2 WHERE id = $1', [u.id, owner.phone]);
        }
      } else {
        await t.query('INSERT INTO customers(user_id) VALUES ($1) ON CONFLICT DO NOTHING', [u.id]);
      }
      return u;
    });
    const m = role === 'partner' ? await db.one(`SELECT m.role, p.status FROM partner_members m JOIN partners p ON p.id = m.partner_id WHERE m.user_id = $1 AND m.status = 'active'`, [user.id]) : null;
    return { token: L.sign({ uid: user.id, role }), role, isNew: !user.name, partner: m ? { memberRole: m.role, status: m.status } : null };
  });

  // Admin website login. The first owner is created from ADMIN_OWNER_PHONE.
  route('POST', '/admin/auth/otp', 'public', async ({ body }) => {
    const phone = L.normPhone(body.phone);
    let a = await db.one('SELECT * FROM admin_users WHERE phone = $1 AND active', [phone]);
    if (!a && process.env.ADMIN_OWNER_PHONE && L.normPhone(process.env.ADMIN_OWNER_PHONE) === phone) {
      const any = await db.one('SELECT count(*)::int AS n FROM admin_users');
      if (any.n === 0) a = await db.one(`INSERT INTO admin_users(phone, name, role) VALUES ($1, 'Owner', 'owner') RETURNING *`, [phone]);
    }
    if (!a) throw L.forbidden('This number is not an admin.');
    return issue(phone, 'admin');
  });
  route('POST', '/admin/auth/verify', 'public', async ({ body }) => {
    const phone = L.normPhone(body.phone);
    await check(phone, body.code, 'admin');
    const a = await db.one('SELECT * FROM admin_users WHERE phone = $1 AND active', [phone]);
    if (!a) throw L.forbidden('This number is not an admin.');
    return { token: L.sign({ aid: a.id }, 7), admin: { name: a.name, role: a.role } };
  });
};
