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
})().catch((e) => { console.error('migration failed:', e.message, e.detail || ''); process.exit(1); });
