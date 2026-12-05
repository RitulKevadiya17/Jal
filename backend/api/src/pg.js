'use strict';
// Minimal PostgreSQL client using only Node built-ins (net, tls, crypto).
// Supports: TLS (sslmode=require, SNI for Neon), SCRAM-SHA-256 / MD5 / cleartext auth,
// parameterised queries (extended protocol), a small pool, and transactions.
// Good for the demo server; the production NestJS backend will use the standard `pg` driver.

const net = require('net');
const tls = require('tls');
const crypto = require('crypto');

class PgError extends Error {
  constructor(fields) {
    super(fields.M || 'PostgreSQL error');
    this.code = fields.C;
    this.detail = fields.D;
    this.constraint = fields.n;
    this.severity = fields.S;
  }
}

function parseUrl(url) {
  const u = new URL(url);
  return {
    host: u.hostname,
    port: Number(u.port || 5432),
    user: decodeURIComponent(u.username),
    password: decodeURIComponent(u.password),
    database: decodeURIComponent(u.pathname.replace(/^\//, '')) || 'postgres',
    ssl: (u.searchParams.get('sslmode') || 'disable') !== 'disable',
    socketPath: u.searchParams.get('host') || null, // e.g. ?host=/tmp for a unix socket
  };
}

// ---------------- value parsing by type OID ----------------
const INT = new Set([20, 21, 23, 26]);
const FLOAT = new Set([700, 701, 1700]);
const JSONT = new Set([114, 3802]);
const ARR = new Set([1000, 1005, 1007, 1009, 1015, 1016, 1021, 1022, 2951, 1231]);
function parseArray(s, oid) {
  if (s === '{}') return [];
  const inner = s.slice(1, -1);
  const out = [];
  let cur = '', q = false, esc = false, quoted = false;
  for (const ch of inner) {
    if (esc) { cur += ch; esc = false; continue; }
    if (ch === '\\') { esc = true; continue; }
    if (ch === '"') { q = !q; quoted = true; continue; }
    if (ch === ',' && !q) { out.push(!quoted && cur === 'NULL' ? null : cur); cur = ''; quoted = false; continue; }
    cur += ch;
  }
  out.push(!quoted && cur === 'NULL' ? null : cur);
  const num = oid === 1005 || oid === 1007 || oid === 1016 || oid === 1021 || oid === 1022 || oid === 1231;
  return num ? out.map((v) => (v === null ? null : Number(v))) : out;
}
// Postgres prints offsets as +05:30, +00 or -03 depending on the server time zone.
function parseTimestamp(text, noZone) {
  if (text === 'infinity' || text === '-infinity') return text;
  let t = text.replace(' ', 'T');
  if (noZone) t += 'Z';
  else t = t.replace(/([+-]\d\d)$/, '$1:00').replace(/([+-]\d\d:\d\d):\d\d$/, '$1');
  const d = new Date(t);
  return isNaN(d) ? text : d.toISOString();
}
function parseValue(text, oid) {
  if (text === null) return null;
  if (oid === 16) return text === 't';
  if (INT.has(oid)) { const n = Number(text); return Number.isSafeInteger(n) ? n : text; }
  if (FLOAT.has(oid)) return Number(text);
  if (JSONT.has(oid)) return JSON.parse(text);
  if (oid === 1184 || oid === 1114) return parseTimestamp(text, oid === 1114);
  if (ARR.has(oid)) return parseArray(text, oid);
  return text; // text, uuid, date (YYYY-MM-DD), time, enums ...
}
function encodeParam(v) {
  if (v === null || v === undefined) return null;
  if (v instanceof Date) return v.toISOString();
  if (Array.isArray(v)) return '{' + v.map((x) => (x === null ? 'NULL' : '"' + String(x).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"')).join(',') + '}';
  if (typeof v === 'object') return JSON.stringify(v);
  if (typeof v === 'boolean') return v ? 't' : 'f';
  return String(v);
}

// ---------------- one connection ----------------
class Connection {
  constructor(cfg) {
    this.cfg = cfg;
    this.buf = Buffer.alloc(0);
    this.waiters = [];
    this.dead = false;
  }

  async connect() {
    const c = this.cfg;
    // Prefer IPv4: some hosts (e.g. Render free) have no IPv6 route, and Node's
    // dual-stack racing then fails with an empty AggregateError.
    const open = (opts) => new Promise((res, rej) => {
      const so = net.connect(opts);
      so.setTimeout(20000, () => so.destroy(Object.assign(new Error(`connect timeout to ${c.host}:${c.port}`), { code: 'ETIMEDOUT' })));
      so.once('connect', () => { so.setTimeout(0); res(so); });
      so.once('error', rej);
    });
    let sock;
    if (c.socketPath) sock = await open({ path: `${c.socketPath}/.s.PGSQL.${c.port}` });
    else {
      try {
        sock = await open({ host: c.host, port: c.port, family: net.isIP(c.host) ? undefined : 4, autoSelectFamily: false });
      } catch (e4) {
        sock = await open({ host: c.host, port: c.port }).catch(() => { throw e4; });
      }
    }
    if (c.ssl) {
      const req = Buffer.alloc(8); req.writeInt32BE(8, 0); req.writeInt32BE(80877103, 4);
      sock.write(req);
      const ans = await new Promise((res, rej) => { sock.once('data', res); sock.once('error', rej); });
      if (ans[0] !== 0x53) throw new Error('Server refused SSL');
      sock = tls.connect({ socket: sock, servername: net.isIP(c.host) ? undefined : c.host, rejectUnauthorized: process.env.PG_SSL_NO_VERIFY !== '1' });
      await new Promise((res, rej) => { sock.once('secureConnect', res); sock.once('error', rej); });
    }
    this.sock = sock;
    sock.on('data', (d) => this._onData(d));
    sock.on('error', (e) => this._fail(e));
    sock.on('close', () => this._fail(new Error('connection closed')));

    // startup
    const params = Buffer.from(`user\0${c.user}\0database\0${c.database}\0application_name\0jallink-api\0client_encoding\0UTF8\0DateStyle\0ISO, YMD\0TimeZone\0Asia/Kolkata\0\0`);
    const start = Buffer.alloc(8); start.writeInt32BE(8 + params.length, 0); start.writeInt32BE(196608, 4);
    sock.write(Buffer.concat([start, params]));
    await this._auth();
  }

  _fail(e) {
    this.dead = true;
    const w = this.waiters; this.waiters = [];
    w.forEach((x) => x.reject(e));
  }

  _onData(d) {
    this.buf = Buffer.concat([this.buf, d]);
    while (this.buf.length >= 5) {
      const len = this.buf.readInt32BE(1);
      if (this.buf.length < len + 1) break;
      const type = String.fromCharCode(this.buf[0]);
      const body = this.buf.subarray(5, len + 1);
      this.buf = this.buf.subarray(len + 1);
      if (type === 'N' || type === 'S' || type === 'K' || type === 'A') continue; // notice, param status, key data, notify
      const w = this.waiters[0];
      if (w) w.onMsg(type, body);
    }
  }

  _next(handler) {
    // Collect messages until handler returns a non-undefined value.
    return new Promise((resolve, reject) => {
      const w = {
        reject,
        onMsg: (type, body) => {
          try {
            const r = handler(type, body);
            if (r !== undefined) { this.waiters.shift(); resolve(r); }
          } catch (e) { this.waiters.shift(); reject(e); }
        },
      };
      this.waiters.push(w);
    });
  }

  _send(type, payload) {
    const head = Buffer.alloc(5);
    head.write(type, 0, 'ascii');
    head.writeInt32BE(payload.length + 4, 1);
    this.sock.write(Buffer.concat([head, payload]));
  }

  async _auth() {
    const c = this.cfg;
    let scram = null;
    let pendingError = null;
    await this._next((type, body) => {
      if (type === 'E') { pendingError = new PgError(parseFields(body)); return undefined; }
      if (type === 'Z') { if (pendingError) throw pendingError; return true; }
      if (type !== 'R') return undefined;
      const code = body.readInt32BE(0);
      if (code === 0) return undefined; // AuthenticationOk; wait for ReadyForQuery
      if (code === 3) { this._send('p', Buffer.from(c.password + '\0')); return undefined; }
      if (code === 5) {
        const salt = body.subarray(4, 8);
        const inner = crypto.createHash('md5').update(c.password + c.user).digest('hex');
        const outer = 'md5' + crypto.createHash('md5').update(Buffer.concat([Buffer.from(inner), salt])).digest('hex');
        this._send('p', Buffer.from(outer + '\0'));
        return undefined;
      }
      if (code === 10) {
        const nonce = crypto.randomBytes(18).toString('base64');
        const first = `n=*,r=${nonce}`;
        scram = { nonce, first };
        const mech = Buffer.from('SCRAM-SHA-256\0');
        const data = Buffer.from('n,,' + first);
        const len = Buffer.alloc(4); len.writeInt32BE(data.length, 0);
        this._send('p', Buffer.concat([mech, len, data]));
        return undefined;
      }
      if (code === 11) {
        const serverFirst = body.subarray(4).toString();
        const attrs = Object.fromEntries(serverFirst.split(',').map((kv) => [kv[0], kv.slice(2)]));
        if (!attrs.r.startsWith(scram.nonce)) throw new Error('SCRAM nonce mismatch');
        const salted = crypto.pbkdf2Sync(c.password, Buffer.from(attrs.s, 'base64'), Number(attrs.i), 32, 'sha256');
        const clientKey = crypto.createHmac('sha256', salted).update('Client Key').digest();
        const storedKey = crypto.createHash('sha256').update(clientKey).digest();
        const finalNoProof = `c=biws,r=${attrs.r}`;
        const authMsg = `${scram.first},${serverFirst},${finalNoProof}`;
        const sig = crypto.createHmac('sha256', storedKey).update(authMsg).digest();
        const proof = Buffer.alloc(32);
        for (let i = 0; i < 32; i++) proof[i] = clientKey[i] ^ sig[i];
        scram.serverKey = crypto.createHmac('sha256', salted).update('Server Key').digest();
        scram.authMsg = authMsg;
        this._send('p', Buffer.from(`${finalNoProof},p=${proof.toString('base64')}`));
        return undefined;
      }
      if (code === 12) {
        const v = body.subarray(4).toString().split(',').find((x) => x.startsWith('v='));
        const expect = crypto.createHmac('sha256', scram.serverKey).update(scram.authMsg).digest('base64');
        if (!v || v.slice(2) !== expect) throw new Error('SCRAM server signature mismatch');
        return undefined;
      }
      throw new Error('Unsupported auth method ' + code);
    });
  }

  async query(sql, params = []) {
    if (this.dead) throw new Error('connection is closed');
    const cstr = (s) => Buffer.from(s + '\0');
    const i16 = (n) => { const b = Buffer.alloc(2); b.writeInt16BE(n, 0); return b; };
    const i32 = (n) => { const b = Buffer.alloc(4); b.writeInt32BE(n, 0); return b; };
    const parts = [cstr(''), cstr(''), i16(0), i16(params.length)];
    for (const p of params) {
      const e = encodeParam(p);
      if (e === null) parts.push(i32(-1));
      else { const b = Buffer.from(e); parts.push(i32(b.length), b); }
    }
    parts.push(i16(0));
    const result = { rows: [], rowCount: 0, fields: [] };
    let err = null;
    const done = this._next((type, body) => {
      switch (type) {
        case 'T': {
          const n = body.readInt16BE(0); let o = 2; const f = [];
          for (let i = 0; i < n; i++) {
            const end = body.indexOf(0, o); const name = body.toString('utf8', o, end); o = end + 1;
            const oid = body.readInt32BE(o + 6); o += 18;
            f.push({ name, oid });
          }
          result.fields = f; return undefined;
        }
        case 'D': {
          const n = body.readInt16BE(0); let o = 2; const row = {};
          for (let i = 0; i < n; i++) {
            const len = body.readInt32BE(o); o += 4;
            const txt = len === -1 ? null : body.toString('utf8', o, o + len);
            if (len > 0) o += len;
            row[result.fields[i].name] = parseValue(txt, result.fields[i].oid);
          }
          result.rows.push(row); return undefined;
        }
        case 'C': {
          const tag = body.toString('utf8', 0, body.length - 1).split(' ');
          result.rowCount = Number(tag[tag.length - 1]) || result.rows.length; return undefined;
        }
        case 'E': err = new PgError(parseFields(body)); return undefined;
        case 'Z': if (err) throw err; return result;
        default: return undefined; // 1,2,n,s,I
      }
    });
    this._send('P', Buffer.concat([cstr(''), cstr(sql), i16(0)]));
    this._send('B', Buffer.concat(parts));
    this._send('D', Buffer.concat([Buffer.from('P'), cstr('')]));
    this._send('E', Buffer.concat([cstr(''), i32(0)]));
    this._send('S', Buffer.alloc(0));
    return done;
  }

  async simple(sql) {
    // Simple protocol: several statements in one string (used for migrations).
    let err = null;
    const done = this._next((type, body) => {
      if (type === 'E') { err = new PgError(parseFields(body)); return undefined; }
      if (type === 'Z') { if (err) throw err; return true; }
      return undefined;
    });
    this._send('Q', Buffer.from(sql + '\0'));
    return done;
  }

  end() { try { this._send('X', Buffer.alloc(0)); this.sock.end(); } catch (_) { /* ignore */ } this.dead = true; }
}

function parseFields(body) {
  const f = {}; let o = 0;
  while (o < body.length && body[o] !== 0) {
    const code = String.fromCharCode(body[o]); const end = body.indexOf(0, o + 1);
    f[code] = body.toString('utf8', o + 1, end); o = end + 1;
  }
  return f;
}

// ---------------- pool ----------------
class Pool {
  constructor(url, size = 4) {
    this.cfg = parseUrl(url);
    this.size = size;
    this.idle = [];
    this.count = 0;
    this.queue = [];
  }

  async _acquire() {
    while (this.idle.length) {
      const c = this.idle.pop();
      if (!c.dead) return c;
      this.count--;
    }
    if (this.count < this.size) {
      this.count++;
      const c = new Connection(this.cfg);
      try { await c.connect(); } catch (e) { this.count--; throw e; }
      return c;
    }
    return new Promise((res) => this.queue.push(res));
  }

  _release(c) {
    if (c.dead) { this.count--; if (this.queue.length) this._acquire().then(this.queue.shift()).catch(() => {}); return; }
    const w = this.queue.shift();
    if (w) w(c); else this.idle.push(c);
  }

  async query(sql, params) {
    for (let attempt = 0; attempt < 2; attempt++) {
      const c = await this._acquire();
      try { return await c.query(sql, params); }
      catch (e) {
        // Neon closes idle connections (scale to zero): retry once on a fresh one.
        if (c.dead && attempt === 0) continue;
        throw e;
      } finally { this._release(c); }
    }
  }

  async one(sql, params) { return (await this.query(sql, params)).rows[0] || null; }
  async many(sql, params) { return (await this.query(sql, params)).rows; }

  async tx(fn) {
    const c = await this._acquire();
    const t = {
      query: (s, p) => c.query(s, p),
      one: async (s, p) => (await c.query(s, p)).rows[0] || null,
      many: async (s, p) => (await c.query(s, p)).rows,
    };
    try {
      await c.query('BEGIN');
      const r = await fn(t);
      await c.query('COMMIT');
      return r;
    } catch (e) {
      try { if (!c.dead) await c.query('ROLLBACK'); } catch (_) { /* ignore */ }
      throw e;
    } finally { this._release(c); }
  }

  async exec(sql) {
    const c = await this._acquire();
    try { return await c.simple(sql); } finally { this._release(c); }
  }

  end() { this.idle.forEach((c) => c.end()); this.idle = []; }
}

module.exports = { Pool, PgError };
