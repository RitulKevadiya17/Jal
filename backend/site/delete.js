'use strict';
// Account deletion: send a code to the number, then confirm with the code and the word DELETE.
(() => {
  const $ = (id) => document.getElementById(id);
  const form = $('del'), msg = $('msg'), btn = $('bt');
  let step = 'phone';
  const say = (t, kind) => { msg.textContent = t; msg.className = 'msg' + (kind ? ' ' + kind : ''); };
  async function post(path, body) {
    const r = await fetch(path, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(j.message || 'Something went wrong. Please try again.');
    return j;
  }
  form.addEventListener('submit', async (e) => {
    e.preventDefault();
    const phone = $('ph').value.replace(/\D/g, '');
    if (!/^[6-9]\d{9}$/.test(phone)) return say('Enter your 10-digit mobile number.', 'bad');
    btn.disabled = true;
    try {
      if (step === 'phone') {
        const r = await post('/public/delete/otp', { phone });
        step = 'code';
        $('ph').readOnly = true;
        $('cw').hidden = false; $('tw').hidden = false; $('cd').focus();
        btn.textContent = 'Delete my account';
        btn.className = 'danger';
        say(r.test ? 'Test mode: the code is 1234.' : 'If this number has a JalLink account, we sent it a code.');
      } else {
        const r = await post('/public/delete/confirm', { phone, code: $('cd').value.trim(), confirm: $('tx').value });
        say(r.message, 'ok');
        form.querySelectorAll('input,button').forEach((x) => { x.disabled = true; });
        return;
      }
    } catch (err) { say(err.message, 'bad'); }
    btn.disabled = false;
  });
})();
