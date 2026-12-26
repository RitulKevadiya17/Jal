'use strict';
// Phone notifications through Firebase Cloud Messaging (HTTP v1). Free.
// FCM_SERVICE_ACCOUNT = the service-account JSON from Firebase (one line). Without it, nothing is sent
// (the in-app notification list still has every message).
const crypto = require('crypto');
let sa = null;
try { if (process.env.FCM_SERVICE_ACCOUNT) sa = JSON.parse(process.env.FCM_SERVICE_ACCOUNT); } catch { console.error('FCM_SERVICE_ACCOUNT is not valid JSON'); }
let cached = { token: null, exp: 0 };

async function accessToken() {
  if (cached.token && cached.exp > Date.now() + 60e3) return cached.token;
  const now = Math.floor(Date.now() / 1000);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const unsigned = `${enc({ alg: 'RS256', typ: 'JWT' })}.${enc({ iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })}`;
  const sig = crypto.createSign('RSA-SHA256').update(unsigned).sign(sa.private_key).toString('base64url');
  const r = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST', headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${unsigned}.${sig}`, signal: AbortSignal.timeout(8000),
  });
  const j = await r.json();
  if (!j.access_token) throw new Error('fcm token: ' + JSON.stringify(j));
  cached = { token: j.access_token, exp: Date.now() + j.expires_in * 1000 };
  return cached.token;
}

// Returns tokens that FCM says are gone, so the caller can delete them.
async function send(tokens, title, body, data = {}) {
  if (!sa || !tokens.length) return { sent: 0, dead: [] };
  const at = await accessToken();
  const dead = []; let sent = 0;
  for (const token of tokens) {
    const r = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST', headers: { authorization: `Bearer ${at}`, 'content-type': 'application/json' },
      body: JSON.stringify({ message: { token, notification: { title, body }, data: Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)])), android: { priority: 'high' } } }),
      signal: AbortSignal.timeout(8000),
    });
    if (r.ok) sent++; else if (r.status === 404 || r.status === 400) dead.push(token);
  }
  return { sent, dead };
}
module.exports = { live: () => !!sa, send };
