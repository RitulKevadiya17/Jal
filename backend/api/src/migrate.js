'use strict';
// Applies backend/db/migrations/*.sql once each, in order (tracked in schema_migrations).
// Runs automatically before the server starts on Render.
const fs = require('fs');
const path = require('path');
const { Pool } = require('./pg');

(async () => {
  const url = process.env.DATABASE_URL;
  if (!url) { console.error('DATABASE_URL is not set'); process.exit(1); }
  const db = new Pool(url, 1);
  try { const u = new URL(url); console.log(`database: ${u.hostname}:${u.port || 5432}${u.pathname} (ssl ${u.searchParams.get('sslmode') || 'off'})`); }
  catch { console.error('DATABASE_URL is not a valid postgresql:// address. Paste only the connection string, without psql or quotes.'); process.exit(1); }
  // Neon may be waking from sleep: try a few times before giving up.
  for (let i = 1; ; i++) {
    try { await db.one('SELECT 1 AS ok'); break; } catch (e) {
      console.error(`connect attempt ${i} failed:`, describe(e));
      if (i >= 4) throw e;
      await new Promise((r) => setTimeout(r, 3000 * i));
    }
  }
  const dir = path.join(__dirname, '..', '..', 'db', 'migrations');
  await db.exec('CREATE TABLE IF NOT EXISTS schema_migrations (name TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT now())');
  const done = new Set((await db.many('SELECT name FROM schema_migrations')).map((r) => r.name));
  const skipDemo = process.env.SEED_DEMO === '0';
  for (const f of fs.readdirSync(dir).filter((x) => x.endsWith('.sql')).sort()) {
    if (done.has(f)) continue;
    if (skipDemo && /demo/.test(f)) { console.log('skip', f); continue; }
    process.stdout.write(`apply ${f} ... `);
    const sql = fs.readFileSync(path.join(dir, f), 'utf8');
    await db.exec(`BEGIN;\n${sql}\n;INSERT INTO schema_migrations(name) VALUES ('${f}');\nCOMMIT;`);
    console.log('ok');
  }
  db.end();
  console.log('database up to date');
})().catch((e) => { console.error('migration failed:', describe(e)); process.exit(1); });

function describe(e) {
  if (!e) return 'unknown error';
  const parts = [e.name, e.code, e.message, e.detail].filter(Boolean);
  if (e.errors) parts.push('[' + e.errors.map((x) => `${x.code || ''} ${x.address || ''}:${x.port || ''} ${x.message}`).join('; ') + ']');
  return parts.join(' | ') || String(e);
}
