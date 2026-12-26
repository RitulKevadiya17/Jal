'use strict';
// Shared helpers: errors, IST clock, dates, money, crypto.
const crypto = require('crypto');

class HttpError extends Error { constructor(status, code, message) { super(message || code); this.status = status; this.code = code; } }
const bad = (code, msg) => new HttpError(400, code, msg);
const notFound = (msg) => new HttpError(404, 'not_found', msg || 'Not found');
const forbidden = (msg) => new HttpError(403, 'forbidden', msg || 'Not allowed');
const conflict = (code, msg) => new HttpError(409, code, msg);

// ---- clock. Tests may move it with ALLOW_TEST_CLOCK=1 (never in production).
let offsetMs = 0;
const clock = {
  now: () => new Date(Date.now() + offsetMs),
  set: (iso) => { offsetMs = new Date(iso).getTime() - Date.now(); },
  reset: () => { offsetMs = 0; },
};
const IST = 5.5 * 3600e3;
const istParts = (d = clock.now()) => { const x = new Date(d.getTime() + IST); return { date: x.toISOString().slice(0, 10), hour: x.getUTCHours(), minute: x.getUTCMinutes() }; };
const today = () => istParts().date;
const addDays = (d, n) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const daysBetween = (a, b) => Math.round((new Date(b + 'T00:00:00Z') - new Date(a + 'T00:00:00Z')) / 864e5);
const isoDow = (d) => { const w = new Date(d + 'T00:00:00Z').getUTCDay(); return w === 0 ? 7 : w; }; // 1=Mon..7=Sun
const istTime = (date, hh, mm = 0) => new Date(new Date(`${date}T${String(hh).padStart(2, '0')}:${String(mm).padStart(2, '0')}:00Z`).getTime() - IST);
const fmtDate = (d) => new Date(d + 'T00:00:00Z').toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', timeZone: 'UTC' });
const fmtTime = (t) => new Date(new Date(t).getTime()).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Kolkata' });
const dstr = (v) => (v instanceof Date ? new Date(v.getTime() - v.getTimezoneOffset() * 60000).toISOString().slice(0, 10) : String(v).slice(0, 10));

// ---- phone
const normPhone = (p) => {
  const d = String(p || '').replace(/\D/g, '').slice(-10);
  if (!/^[6-9]\d{9}$/.test(d)) throw bad('invalid_phone', 'Enter a valid 10-digit mobile number');
  return '+91' + d;
};
const showPhone = (p) => (p ? p.replace(/^\+91(\d{5})(\d{5})$/, '+91 $1 $2') : '');

// ---- money (paise)
const rupee = (paise) => '₹' + (paise / 100).toLocaleString('en-IN', { minimumFractionDigits: paise % 100 ? 2 : 0, maximumFractionDigits: 2 });
const toPaise = (v) => { const n = Math.round(Number(v) * 100); if (!Number.isFinite(n) || n <= 0) throw bad('amount', 'Enter an amount'); return n; };

// ---- encryption for bank account and PAN (AES-256-GCM, key from APP_SECRET)
const SECRET = process.env.JWT_SECRET || 'dev-secret-change-me';
const encKey = crypto.createHash('sha256').update('jallink-enc:' + SECRET).digest();
const encrypt = (plain) => {
  const iv = crypto.randomBytes(12); const c = crypto.createCipheriv('aes-256-gcm', encKey, iv);
  const out = Buffer.concat([c.update(String(plain), 'utf8'), c.final()]);
  return [iv, c.getAuthTag(), out].map((b) => b.toString('base64url')).join('.');
};
const decrypt = (s) => {
  const [iv, tag, data] = s.split('.').map((x) => Buffer.from(x, 'base64url'));
  const d = crypto.createDecipheriv('aes-256-gcm', encKey, iv); d.setAuthTag(tag);
  return Buffer.concat([d.update(data), d.final()]).toString('utf8');
};
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');

// ---- tokens
function sign(payload, days = 30) {
  const body = Buffer.from(JSON.stringify({ ...payload, exp: Date.now() + days * 864e5 })).toString('base64url');
  return `${body}.${crypto.createHmac('sha256', SECRET).update(body).digest('base64url')}`;
}
function verify(token) {
  if (!token) return null;
  const [body, sig] = token.split('.');
  if (!body || !sig) return null;
  const expect = crypto.createHmac('sha256', SECRET).update(body).digest('base64url');
  if (sig.length !== expect.length || !crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expect))) return null;
  try { const p = JSON.parse(Buffer.from(body, 'base64url').toString()); return p.exp > Date.now() ? p : null; } catch { return null; }
}

function distanceM(lat1, lng1, lat2, lng2) {
  const R = 6371000, r = Math.PI / 180, dLat = (lat2 - lat1) * r, dLng = (lng2 - lng1) * r;
  const a = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * r) * Math.cos(lat2 * r) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(a));
}
const initials = (n) => (n || '?').trim().split(/\s+/).map((x) => x[0]).slice(0, 2).join('').toUpperCase();

module.exports = { HttpError, bad, notFound, forbidden, conflict, clock, istParts, today, addDays, daysBetween, isoDow, istTime, fmtDate, fmtTime, dstr,
  normPhone, showPhone, rupee, toPaise, encrypt, decrypt, sha, sign, verify, distanceM, initials };
