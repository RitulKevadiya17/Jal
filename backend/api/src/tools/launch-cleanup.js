'use strict';
// Launch-day cleanup: removes everything people did while testing (sign-ins, customers, partners,
// plans, deliveries, payments, wallets, messages), so the live service starts empty.
// Keeps: settings, admin logins, JalLink managers and the audit log (with a note that this ran).
//
// Run it on the server through the wrapper, which takes a backup first:
//   sudo jallink-launch-cleanup
// Directly (for a test database):  DATABASE_URL=... node src/tools/launch-cleanup.js [--yes]
// --managers also removes JalLink managers (only if the ones in the system were made for testing).
const readline = require('readline');
const { Pool } = require('../pg');

const PEOPLE = [
  'otp_codes', 'devices', 'notifications', 'support_requests', 'waitlist', 'moves', 'disputes', 'deliveries', 'day_changes', 'pauses', 'bulk_orders',
  'credit_ledger', 'levels', 'payments', 'plans', 'wallet_ledger', 'withdrawals', 'stage_events', 'partner_referrals', 'leaves', 'areas',
  'partner_members', 'partners', 'customers', 'users',
];
const PHRASE = 'WIPE TEST DATA';

async function main() {
  const args = process.argv.slice(2);
  const url = process.env.DATABASE_URL;
  if (!url) throw new Error('DATABASE_URL is not set.');
  const tables = args.includes('--managers') ? [...PEOPLE, 'managers'] : PEOPLE;
  const db = new Pool(url, 1);
  try {
    console.log('These rows will be removed:');
    let total = 0;
    for (const t of tables) {
      const { n } = await db.one(`SELECT count(*)::int AS n FROM ${t}`);
      total += n;
      if (n) console.log(`  ${t.padEnd(18)} ${n}`);
    }
    const kept = await db.one('SELECT (SELECT count(*) FROM settings)::int AS settings, (SELECT count(*) FROM admin_users)::int AS admins, (SELECT count(*) FROM managers)::int AS managers');
    console.log(`Kept: ${kept.settings} settings, ${kept.admins} admin logins${tables.includes('managers') ? '' : `, ${kept.managers} managers`}, the audit log.`);
    if (!total) { console.log('Nothing to remove.'); return; }

    if (!args.includes('--yes')) {
      const rl = readline.createInterface({ input: process.stdin, output: process.stdout });
      const answer = await new Promise((res) => rl.question(`Type ${PHRASE} to remove ${total} rows for good: `, res));
      rl.close();
      if (answer.trim() !== PHRASE) { console.log('Stopped. Nothing was removed.'); process.exitCode = 1; return; }
    }

    await db.tx(async (t) => {
      // No CASCADE: if any table outside this list points at these rows, Postgres refuses and nothing changes.
      await t.query(`TRUNCATE ${PEOPLE.join(', ')} RESTART IDENTITY`);
      if (tables.includes('managers')) {
        // Admins linked to a test manager keep their login, unlinked.
        await t.query('UPDATE admin_users SET manager_id = NULL WHERE manager_id IS NOT NULL');
        await t.query('DELETE FROM managers');
      }
      await t.query(`INSERT INTO audit_log(admin_id, action, entity, entity_id, detail) VALUES (NULL, 'launch_cleanup', 'database', NULL, $1)`, [JSON.stringify({ rows: total, tables })]);
    });
    console.log(`Done: ${total} test rows removed.`);
  } finally {
    db.end();
  }
}

main().catch((e) => { console.error('Cleanup failed, nothing was removed: ' + e.message); process.exit(1); });
