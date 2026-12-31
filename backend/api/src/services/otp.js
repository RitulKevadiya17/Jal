'use strict';
// One-time codes by SMS (test code 1234 until MSG91 is set up). Used for login, account deletion,
// a new phone number and bank changes; each purpose has its own codes.
const crypto = require('crypto');
const L = require('../lib');
const sms = require('./sms');

module.exports = (db) => ({
  async issue(phone, purpose) {
    const recent = await db.one(`SELECT count(*)::int AS n FROM otp_codes WHERE phone = $1 AND created_at > now() - interval '10 minutes'`, [phone]);
    if (recent.n >= 5) throw L.bad('too_many', 'Too many codes asked for. Try again in 10 minutes.');
    const code = sms.live() ? String(crypto.randomInt(1000, 10000)) : sms.TEST_OTP;
    await db.query(`INSERT INTO otp_codes(phone, code_hash, purpose, expires_at) VALUES ($1,$2,$3, now() + interval '10 minutes')`, [phone, L.sha(phone + ':' + code), purpose]);
    await sms.sendOtp(phone, code);
    return { sent: true, test: !sms.live(), length: 4 };
  },
  async check(phone, code, purpose) {
    const row = await db.one(`SELECT * FROM otp_codes WHERE phone = $1 AND purpose = $2 AND used_at IS NULL ORDER BY created_at DESC LIMIT 1`, [phone, purpose]);
    if (!row) throw L.bad('code_expired', 'Ask for a code first.');
    if (new Date(row.expires_at) < new Date()) throw L.bad('code_expired', 'This code has expired. Ask for a new one.');
    if (row.attempts >= 5) throw L.bad('too_many', 'Too many wrong tries. Ask for a new code.');
    if (row.code_hash !== L.sha(phone + ':' + String(code || '').trim())) {
      await db.query('UPDATE otp_codes SET attempts = attempts + 1 WHERE id = $1', [row.id]);
      throw L.bad('wrong_code', 'That code is not right. Check the SMS and try again.');
    }
    await db.query('UPDATE otp_codes SET used_at = now() WHERE id = $1', [row.id]);
  },
});
