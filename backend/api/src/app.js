'use strict';
// JalLink API v3 — Node 20+ built-ins only.
// Env: DATABASE_URL, JWT_SECRET, ADMIN_OWNER_PHONE (first admin), PORT. Optional service keys: see services/*.js.
const http = require('http');
const fs = require('fs');
const path = require('path');
const { Pool } = require('./pg');
const L = require('./lib');
const core = require('./core');

const PORT = Number(process.env.PORT || 8080);
if (!process.env.DATABASE_URL) { console.error('DATABASE_URL is not set'); process.exit(1); }
if (process.env.NODE_ENV === 'production' && !process.env.JWT_SECRET) { console.error('JWT_SECRET is not set'); process.exit(1); }
const db = new Pool(process.env.DATABASE_URL, Number(process.env.PG_POOL || 6));
core.init(db);

// ---------------------------------------------------------------- router
const routes = [];
function route(method, p, guard, fn) {
  const keys = [];
  const re = new RegExp('^' + p.replace(/:(\w+)/g, (_, k) => { keys.push(k); return '([^/]+)'; }) + '$');
  routes.push({ method, re, keys, guard, fn });
}

// Admin role permissions
const PERMS = {
  owner: ['*'],
  operations: ['view', 'partners', 'customers', 'disputes', 'moves', 'support'],
  finance: ['view', 'money', 'stages'],
  manager: ['view_own'],
};
const can = (role, perm) => (PERMS[role] || []).includes('*') || (PERMS[role] || []).includes(perm) || (perm === 'view' && role === 'manager');

async function loadWho(req, guard) {
  const who = L.verify((req.headers.authorization || '').replace(/^Bearer /, ''));
  if (guard === 'public') return { who };
  if (!who) throw new L.HttpError(401, 'unauthorized', 'Please log in again');
  if (guard.startsWith('admin')) {
    if (!who.aid) throw new L.HttpError(401, 'unauthorized', 'Please log in again');
    const a = await db.one('SELECT * FROM admin_users WHERE id = $1 AND active', [who.aid]);
    if (!a) throw new L.HttpError(401, 'unauthorized', 'This admin login is not active');
    const perm = guard.split(':')[1] || 'view';
    if (!can(a.role, perm)) throw L.forbidden('Your role cannot do this');
    db.query('UPDATE admin_users SET last_seen = now() WHERE id = $1', [a.id]).catch(() => {});
    return { who, admin: a };
  }
  if (!who.uid) throw new L.HttpError(401, 'unauthorized', 'Please log in again');
  const user = await db.one(`SELECT * FROM users WHERE id = $1 AND status = 'active'`, [who.uid]);
  if (!user) throw new L.HttpError(401, 'unauthorized', 'This account was deleted');
  if (guard === 'user') return { who, user };
  if (guard === 'customer') {
    if (who.role !== 'customer') throw L.forbidden();
    await db.query('INSERT INTO customers(user_id) VALUES ($1) ON CONFLICT DO NOTHING', [user.id]);
    const customer = await db.one('SELECT * FROM customers WHERE user_id = $1', [user.id]);
    return { who, user, customer };
  }
  // partner guards
  if (who.role !== 'partner') throw L.forbidden();
  const member = await db.one(`SELECT * FROM partner_members WHERE user_id = $1 AND status = 'active'`, [user.id]);
  if (guard === 'partner_any') return { who, user, member };
  if (!member) throw L.conflict('setup_required', 'Finish setting up your water business first.');
  const partner = await db.one('SELECT * FROM partners WHERE id = $1', [member.partner_id]);
  if (guard === 'owner' && member.role !== 'owner') throw L.forbidden('Only the owner can do this');
  return { who, user, member, partner };
}

async function readJson(req, max = 1e6) {
  const chunks = []; let size = 0;
  for await (const c of req) { size += c.length; if (size > max) throw L.bad('too_large', 'The file is too big. Use a photo under 2.5 MB.'); chunks.push(c); }
  if (!chunks.length) return {};
  const raw = Buffer.concat(chunks).toString();
  try { const j = JSON.parse(raw); if (j && typeof j === 'object') Object.defineProperty(j, '__raw', { value: raw }); return j; } catch { throw L.bad('invalid_json'); }
}

// Admin website: static files from /admin
const ADMIN_DIR = path.join(__dirname, '..', '..', 'admin');
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.svg': 'image/svg+xml' };
function serveAdmin(urlPath, res) {
  let rel = urlPath.replace(/^\/admin\/?/, '') || 'index.html';
  if (!path.extname(rel)) rel = 'index.html';
  const file = path.join(ADMIN_DIR, path.normalize(rel).replace(/^(\.\.[/\\])+/, ''));
  if (!file.startsWith(ADMIN_DIR) || !fs.existsSync(file)) { res.writeHead(404); return res.end('Not found'); }
  res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache',
    'Content-Security-Policy': "default-src 'self'; style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; img-src 'self' data: https://*.tile.openstreetmap.org; connect-src 'self'" });
  fs.createReadStream(file).pipe(res);
}

const site = require('./site');

// ---------------------------------------------------------------- safety
// The visitor's real address. Behind Caddy (and Cloudflare) the connection comes from this machine,
// and Caddy passes the real address in X-Real-IP. Anything else can't set it.
function clientIp(req) {
  const peer = req.socket.remoteAddress || '';
  const local = peer === '127.0.0.1' || peer === '::1' || peer === '::ffff:127.0.0.1';
  return (local && req.headers['x-real-ip']) || peer;
}

// Speed limit per visitor address, kept in memory (one server). Logins and the public delete form
// get a much lower limit than normal app use.
const LIMITS = [
  { test: (p) => p.startsWith('/auth/') || p.startsWith('/admin/auth/') || p.startsWith('/public/'), per: 60e3, max: 20, name: 'login' },
  { test: () => true, per: 60e3, max: 300, name: 'all' },
];
const hits = new Map();
function limited(ip, pathname) {
  const rule = LIMITS.find((r) => r.test(pathname));
  const key = rule.name + '|' + ip, now = Date.now();
  let h = hits.get(key);
  if (!h || now - h.start > rule.per) { h = { start: now, n: 0 }; hits.set(key, h); }
  h.n += 1;
  return h.n > rule.max ? Math.ceil((h.start + rule.per - now) / 1000) : 0;
}
setInterval(() => { const now = Date.now(); for (const [k, h] of hits) if (now - h.start > 120e3) hits.delete(k); }, 60e3).unref();

// Alerts: when ALERT_URL is set (for example an ntfy.sh topic for phone alerts), errors are sent
// there, at most one every 10 minutes, so you hear about problems before customers call.
let lastAlert = 0, missed = 0;
function alert(text) {
  const url = process.env.ALERT_URL;
  if (!url) return;
  const now = Date.now();
  if (now - lastAlert < 600e3) { missed += 1; return; }
  const body = `JalLink: ${text}${missed ? ` (+${missed} more since the last alert)` : ''}`;
  lastAlert = now; missed = 0;
  fetch(url, { method: 'POST', body, headers: { 'content-type': 'text/plain', Title: 'JalLink server' }, signal: AbortSignal.timeout(5000) }).catch(() => {});
}
core.onAlert = alert;

const CORS = process.env.CORS_ORIGIN || ''; // only for local development of a web front end
const server = http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://x');
  const ip = clientIp(req);
  const wait = process.env.NO_RATE_LIMIT === '1' ? 0 : limited(ip, url.pathname);
  if (wait) {
    res.writeHead(429, { 'Content-Type': 'application/json; charset=utf-8', 'Retry-After': String(wait) });
    return res.end(JSON.stringify({ error: 'too_many', message: `Too many tries. Please wait ${wait} seconds and try again.` }));
  }
  try { if (await site.handle(req, res, url, core.settings)) return; } catch (e) { console.error('site', e); }
  if (req.method === 'GET' && (url.pathname === '/admin' || url.pathname.startsWith('/admin/')) && !routes.some((x) => x.method === 'GET' && x.re.test(url.pathname))) return serveAdmin(url.pathname, res);
  if (CORS) {
    res.setHeader('Access-Control-Allow-Origin', CORS);
    res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, OPTIONS');
    if (req.method === 'OPTIONS') { res.writeHead(204); return res.end(); }
  }
  const started = Date.now();
  let status = 200, out;
  try {
    const r = routes.find((x) => x.method === req.method && x.re.test(url.pathname));
    if (!r) throw L.notFound('No such endpoint');
    const m = url.pathname.match(r.re);
    const params = Object.fromEntries(r.keys.map((k, i) => [k, decodeURIComponent(m[i + 1])]));
    const ctx = await loadWho(req, r.guard);
    const body = req.method === 'GET' ? {} : await readJson(req, /^\/(admin\/)?files$/.test(url.pathname) ? 3.6e6 : 1e6);
    out = await r.fn({ ...ctx, params, query: Object.fromEntries(url.searchParams), body, raw: body.__raw || '', headers: req.headers });
  } catch (e) {
    const own = e instanceof L.HttpError;
    status = e.status || (e.code === '22P02' ? 404 : e.code === '23505' ? 409 : e.code && /^2/.test(e.code) ? 400 : 500);
    out = { error: own ? e.code : ({ 500: 'server_error', 409: 'duplicate', 404: 'not_found' }[status] || 'invalid'),
      message: own || e.status ? e.message : ({ 500: 'Something went wrong. Please try again.', 409: 'That already exists.', 404: 'Not found.' }[status] || 'Check the details and try again.') };
    if (!own && status === 400) console.warn('db 400', e.code, e.message);
    if (status === 500) { console.error(e); alert(`error on ${req.method} ${url.pathname}: ${String(e.message || e).slice(0, 200)}`); }
  }
  if (status === 200 && out && out.__raw) {
    // Files and the bill page. Uploaded files never run as pages on our domain.
    const r = out.__raw;
    const headers = { 'Content-Type': r.type, 'Cache-Control': r.cache || 'no-store', 'X-Content-Type-Options': 'nosniff' };
    if (!/^text\/html/.test(r.type)) headers['Content-Security-Policy'] = "default-src 'none'; sandbox";
    else headers['Content-Security-Policy'] = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'";
    res.writeHead(200, headers);
    res.end(r.body);
  } else {
    res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff' });
    res.end(JSON.stringify(out ?? {}));
  }
  if (!url.pathname.startsWith('/health')) console.log(`${req.method} ${url.pathname} ${status} ${Date.now() - started}ms`);
});

const ctx = { db, route, core, can };
route('GET', '/', 'public', async () => ({ name: 'JalLink API', version: 3, ok: true }));
route('GET', '/health', 'public', async () => {
  try { await db.one('SELECT 1'); } catch (e) { alert('database not reachable'); throw new L.HttpError(503, 'down', 'Database not reachable'); }
  return { ok: true, time: L.clock.now().toISOString() };
});
require('./routes/auth')(ctx);
require('./routes/customer')(ctx);
require('./routes/partner')(ctx);
require('./routes/admin')(ctx);
require('./routes/v4')(ctx);
require('./routes/admin4')(ctx);
require('./routes/webhooks')(ctx);
const jobs = require('./jobs');
jobs.init(db);

if (process.env.ALLOW_TEST_CLOCK === '1') {
  route('POST', '/test/clock', 'public', async ({ body }) => { if (body.reset) L.clock.reset(); else L.clock.set(body.now); return { now: L.clock.now().toISOString() }; });
  route('POST', '/test/jobs', 'public', async ({ body }) => jobs.runAll(body.force !== false));
}

// Slow or half-open connections are dropped instead of tying up the server.
server.headersTimeout = 15e3;
server.requestTimeout = 30e3;
server.keepAliveTimeout = 5e3;
server.listen(PORT, () => {
  console.log(`JalLink API v3 on :${PORT}`);
  if (process.env.NO_JOBS !== '1') jobs.start();
});

// Updates and restarts: finish requests in progress, then stop. systemd starts the new version.
let stopping = false;
function stop(sig) {
  if (stopping) return;
  stopping = true;
  console.log(`${sig}: stopping`);
  jobs.stop();
  server.close(() => { try { db.end(); } finally { process.exit(0); } });
  setTimeout(() => process.exit(0), 10e3).unref();
}
process.on('SIGTERM', () => stop('SIGTERM'));
process.on('SIGINT', () => stop('SIGINT'));
process.on('uncaughtException', (e) => { console.error('crash', e); alert(`server crashed: ${String(e.message || e).slice(0, 200)} (restarting)`); setTimeout(() => process.exit(1), 1000); });
process.on('unhandledRejection', (e) => { console.error('unhandled', e); alert(`unhandled error: ${String((e && e.message) || e).slice(0, 200)}`); });
module.exports = { server, db };
