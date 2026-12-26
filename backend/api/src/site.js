'use strict';
// Public website: home, privacy, terms, refunds, partner rules, contact and account deletion.
// The pages read their numbers and business details from the admin settings, so they always
// match how the app actually works.
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const SITE_DIR = path.join(__dirname, '..', '..', 'site');
// The test app (APK) for the live test, put there with: sudo jallink-publish-apk app-release.apk
const DOWNLOAD_DIR = process.env.DOWNLOAD_DIR || '/var/lib/jallink/download';
const APK = () => path.join(DOWNLOAD_DIR, 'jallink.apk');
const TYPES = { '.css': 'text/css; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.svg': 'image/svg+xml', '.ttf': 'font/ttf', '.txt': 'text/plain; charset=utf-8' };
const CSP = "default-src 'self'; style-src 'self'; font-src 'self'; img-src 'self' data:; connect-src 'self'; script-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'";

const esc = (v) => String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const rupee = (p) => '₹' + (Number(p || 0) / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 });
const hour = (h) => (h === 12 ? '12 PM' : h === 0 ? '12 AM' : h < 12 ? `${h} AM` : `${h - 12} PM`);
const phone = (p) => { const d = String(p || '').replace(/\D/g, '').slice(-10); return d.length === 10 ? `+91 ${d.slice(0, 5)} ${d.slice(5)}` : ''; };
const date = (s) => { const d = new Date(String(s) + 'T00:00:00+05:30'); return isNaN(d) ? '' : d.toLocaleDateString('en-IN', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Asia/Kolkata' }); };

const NAV = [['/', 'Home'], ['/terms', 'Terms'], ['/refunds', 'Refunds'], ['/privacy', 'Privacy'], ['/partner-rules', 'Partner rules'], ['/contact', 'Contact']];

const JAR = `<svg class="jar" viewBox="0 0 150 215" role="img" aria-label="A 20 litre water jar"><defs><linearGradient id="w" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#8FDCF2"/><stop offset="1" stop-color="#2E8FE6"/></linearGradient><clipPath id="j"><path d="M30 60q0-16 20-20l8-2V22h34v16l8 2q20 4 20 20v130q0 16-16 16H46q-16 0-16-16z"/></clipPath></defs><path d="M30 60q0-16 20-20l8-2V22h34v16l8 2q20 4 20 20v130q0 16-16 16H46q-16 0-16-16z" fill="#F7FBFC"/><rect clip-path="url(#j)" x="0" y="92" width="150" height="130" fill="url(#w)"/><rect x="54" y="12" width="42" height="12" rx="3" fill="#0F7C80"/><path d="M30 60q0-16 20-20l8-2V22h34v16l8 2q20 4 20 20v130q0 16-16 16H46q-16 0-16-16z" fill="none" stroke="#10302E" stroke-width="2.2"/></svg>`;

function layout(S, here, title, body, { script, hidden } = {}) {
  const biz = esc(S.business_name || 'JalLink');
  return `<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)} · ${biz}</title><meta name="description" content="JalLink: 20 litre water jars delivered by local partners in ${esc(S.city || 'Surat')}.">
${hidden ? '<meta name="robots" content="noindex">' : ''}<link rel="icon" href="/site/icon.svg" type="image/svg+xml"><link rel="stylesheet" href="/site/site.css"></head><body>
<header class="bar"><div class="in"><a class="home" href="/"><img src="/site/icon.svg" width="22" height="22" alt="">JalLink</a>
<nav aria-label="Pages">${NAV.map(([h, t]) => `<a href="${h}"${h === here ? ' aria-current="page"' : ''}>${t}</a>`).join('')}</nav></div></header>
<main>${body}</main>
<footer><div class="in"><span>© ${new Date().getFullYear()} ${biz}</span><a href="/delete-account">Delete your account</a><a href="/contact">Contact</a><a href="/site/fonts/OFL.txt">Font licence</a></div></footer>
${script ? `<script src="${script}"></script>` : ''}</body></html>`;
}

const updated = (S) => (S.policies_updated ? `<p class="updated">Last updated ${esc(date(S.policies_updated))}</p>` : '');
const who = (S) => esc(S.business_name || 'JalLink');
const contactLine = (S) => [S.support_email && `<a href="mailto:${esc(S.support_email)}">${esc(S.support_email)}</a>`, phone(S.support_phone) && esc(phone(S.support_phone))].filter(Boolean).join(' · ') || 'the Help screen in the app';

// ------------------------------------------------------------------ pages

const PAGES = {
  '/': (S) => layout(S, '/', 'Water jars at your door', `
<div class="hero">${JAR}<div><h1>Water jars at your door, without the phone calls.</h1>
<p class="lead">JalLink connects homes in ${esc(S.city || 'Surat')} with local partners who deliver 20 litre jars, on a plan you control.</p></div></div>
<div class="steps">
<div class="card"><b>Pick a partner</b>Put your home on the map and see who delivers there, with their price.</div>
<div class="card"><b>Choose a plan</b>${(S.plan_lengths || [14, 28]).join(' or ')} bottles: every day, alternate days or chosen days.</div>
<div class="card"><b>Change any day</b>Skip, add or pause by ${hour(S.change_cutoff_hour ?? 20)} the evening before.</div>
</div>
<h2>Deliver water with JalLink</h2>
<p>Own a water jar business? Get customers near you, a clear route every morning and your money in your bank. Install the JalLink app and choose “I deliver water”.</p>`),

  '/terms': (S) => layout(S, '/terms', 'Terms of use', `
<h1>Terms of use</h1>${updated(S)}
<p>These terms are an agreement between you and ${who(S)} (“JalLink”, “we”) for using the JalLink app and website. By creating an account you accept them. If you don’t agree, please don’t use JalLink.</p>
<h2>What JalLink is</h2>
<p>JalLink is a platform that connects customers with independent local water partners (“partners”) who deliver 20 litre drinking water jars. The partner, not JalLink, supplies the water and makes the delivery, and is responsible for the water’s quality and for following the laws that apply to their business. JalLink runs the app, takes payments, and helps settle problems between customers and partners.</p>
<h2>Your account</h2>
<ul><li>You must be 18 or older and sign in with your own Indian mobile number.</li>
<li>Keep your details correct, especially your address, floor and whether there is a lift, because prices and deliveries depend on them.</li>
<li>You are responsible for what happens in your account. Tell us if you think someone else is using it.</li></ul>
<h2>Plans</h2>
<ul><li>A plan is a number of bottles (${(S.plan_lengths || [14, 28]).join(' or ')}) from one partner, delivered every day, on alternate days or on days you choose, a set number at a time.</li>
<li>The price per bottle is set by the partner for your area. A bottle can cost more from floor ${esc(S.upper_floor_from ?? 2)} when there is no lift.</li>
<li>JalLink adds a fee of ${rupee(S.plan_fee_paise ?? 1000)} to each plan. Bulk orders${S.bulk_fee_paise ? ` have a fee of ${rupee(S.bulk_fee_paise)}` : ' have no fee'}.</li>
<li>When you buy your first plan you choose once between <b>Direct Delivery</b> (the plan price and the fee) and <b>JalLink Benefits</b> (${esc(S.benefits_extra_pct ?? 15)}% more, which you share as levels with people you know). This choice can only be changed by JalLink to fix a mistake.</li>
<li>Each plan is valid for the days its schedule needs plus ${esc(S.extra_valid_days ?? 30)} spare days, rounded up to 5. Bottles not used by the end of the validity are lost.</li></ul>
<h2>Requests and payment</h2>
<ul><li>When you ask a partner for a plan, you pay and the money is held. The partner has ${esc(S.accept_window_min ?? 60)} minutes (counted only between ${hour((S.accept_hours || {}).from ?? 7)} and ${hour((S.accept_hours || {}).to ?? 21)}) to accept.</li>
<li>If they accept, the payment is taken. If they decline or don’t answer in time, the hold is released and you are not charged.</li>
<li>Renewals start the day after your current plan ends.</li></ul>
<h2>Changing, pausing and stopping</h2>
<ul><li>You can change the number of bottles for a day, or skip a day, until ${hour(S.change_cutoff_hour ?? 20)} the evening before. Skipped bottles stay in your plan; the end date does not move.</li>
<li>You can pause for up to ${esc(S.pause_days_per_plan ?? 15)} days in each plan. Paused days are added to your validity.</li>
<li>You can stop after your current plan, or end a plan early. Plans are not refunded (see the <a href="/refunds">refund policy</a>).</li>
<li>Your address is fixed while a plan runs. If you move, write to JalLink and we move your plan to a partner who delivers there.</li></ul>
<h2>Deliveries and problems</h2>
<ul><li>When a partner marks a delivery, you get a message. If the bottle didn’t come, report it in the app within ${esc(S.report_window_hours ?? 3)} hours.</li>
<li>The partner is asked to bring it the same day. If it isn’t delivered by 9 PM, the bottle goes back into your plan and your plan gets an extra day. If the partner says they did deliver, JalLink decides.</li>
<li>If a partner misses a delivery, the bottle stays in your plan and the plan gets an extra day.</li></ul>
<h2>Levels and credit (JalLink Benefits)</h2>
<ul><li>You can give up to ${esc(S.levels_give ?? 3)} levels and receive up to ${esc(S.levels_receive ?? 10)}. Each level you receive gives you ${esc(S.level_pct ?? 5)}% of the giver’s plan price as credit every time they buy a plan.</li>
<li>Credit is used automatically on your next plan. It is not cash, can’t be withdrawn or transferred, and does not pay the JalLink fee.</li>
<li>A level ends when the giver has had no plan for ${esc(S.level_inactive_days ?? 60)} days, or when either person leaves JalLink Benefits or deletes their account.</li>
<li>Don’t create accounts or levels that aren’t real people buying water. We can remove levels and credit that break this rule.</li></ul>
<h2>What we ask of you</h2>
<ul><li>Be respectful to partners and their team. Don’t pay partners in cash for JalLink plans.</li>
<li>Don’t misuse the app, report deliveries falsely, or try to get around payments.</li></ul>
<h2>Our responsibility</h2>
<p>We work to keep JalLink running and to settle problems fairly, but we can’t promise the app will always be available. To the extent the law allows, JalLink’s total responsibility to you for any claim is limited to the amount you paid for the plan the claim is about. Nothing in these terms limits your rights under Indian consumer law.</p>
<h2>Ending your account</h2>
<p>You can delete your account at any time in the app or on <a href="/delete-account">this page</a>. We can suspend accounts that break these terms; we will tell you why.</p>
<h2>Changes and law</h2>
<p>We may update these terms. We will tell you in the app before important changes apply. These terms are governed by the laws of India, and the courts of ${esc(S.city || 'Surat')}, Gujarat have jurisdiction.</p>
<h2>Contact</h2><p>${contactLine(S)}${S.business_address ? `<br>${esc(S.business_address)}` : ''}</p>`),

  '/refunds': (S) => layout(S, '/refunds', 'Cancellation and refund policy', `
<h1>Cancellation and refund policy</h1>${updated(S)}
<div class="note">In short: you are only charged when a partner accepts your plan. Once a plan starts, it is not refunded, but you can skip days, pause, or stop after the plan.</div>
<h2>Before a partner accepts</h2>
<ul><li>Your payment is only held, not taken. If the partner declines, or doesn’t accept within ${esc(S.accept_window_min ?? 60)} minutes of open hours, the hold is released automatically and you are not charged.</li>
<li>You can cancel a waiting request yourself in the app. You are not charged.</li>
<li>Your bank or card may take up to 5–7 working days to show a released hold.</li></ul>
<h2>After a plan starts</h2>
<ul><li>Plans and bulk orders are not refunded, in part or in full, once the partner has accepted.</li>
<li>Instead you can skip any day before ${hour(S.change_cutoff_hour ?? 20)} the evening before, pause for up to ${esc(S.pause_days_per_plan ?? 15)} days per plan, or stop after the current plan.</li>
<li>If you end a plan early, or delete your account, the bottles left are lost.</li>
<li>Bottles not used by the end of the plan’s validity are lost.</li></ul>
<h2>When something goes wrong</h2>
<ul><li>A bottle that wasn’t delivered goes back into your plan and your plan gets an extra day (see <a href="/terms">terms</a>). This is how missed deliveries are made good, rather than with money.</li>
<li>If you were charged twice, charged for a request that was never accepted, or charged because of a technical error, we refund that amount to the original payment method within 5–7 working days of confirming it. Write to us at ${contactLine(S)}.</li>
<li>Level credit is never paid out as money.</li></ul>
<h2>No deposit</h2><p>JalLink does not take a deposit for jars.</p>`),

  '/privacy': (S) => layout(S, '/privacy', 'Privacy policy', `
<h1>Privacy policy</h1>${updated(S)}
<p>This policy explains what personal data ${who(S)} (“JalLink”, “we”) collects through the JalLink app and website, why, who we share it with and your rights. We follow India’s Digital Personal Data Protection Act, 2023 and the rules made under it.</p>
<h2>What we collect</h2>
<table><tr><th>Data</th><th>From whom</th><th>Why</th></tr>
<tr><td>Mobile number</td><td>Everyone</td><td>Your login, and so your partner or customer can call you</td></tr>
<tr><td>Name, optional email</td><td>Everyone</td><td>To show who you are and send receipts</td></tr>
<tr><td>Home address, map position, floor, lift, landmark</td><td>Customers</td><td>To find partners who deliver to you, price your plan and deliver</td></tr>
<tr><td>Plans, day changes, deliveries, reports and payments</td><td>Customers</td><td>To run your plan and settle problems</td></tr>
<tr><td>Phone location at the moment a delivery is marked</td><td>Partners and their team</td><td>Proof of delivery when a customer reports a problem. Only taken when “Delivered” is tapped, never in the background</td></tr>
<tr><td>Business name, water source, delivery areas and prices, emergency contact</td><td>Partners</td><td>To show the business to customers and for safety</td></tr>
<tr><td>Bank account, IFSC and PAN</td><td>Partner owners, at the first withdrawal</td><td>To pay you. Stored encrypted</td></tr>
<tr><td>Team members’ names and numbers</td><td>Partner owners</td><td>So team members can sign in and deliver</td></tr>
<tr><td>Phone numbers of people you give or ask a level</td><td>Customers</td><td>To send them the level request</td></tr>
<tr><td>Device notification token</td><td>Everyone</td><td>To send delivery messages and reminders</td></tr>
<tr><td>Messages you send to JalLink</td><td>Everyone</td><td>To help you</td></tr></table>
<p>We don’t collect your contacts, photos, or your location in the background, and we never see your card or UPI details: payments are handled by our payment partner.</p>
<h2>Who sees it</h2>
<ul><li><b>Your partner and their team</b> see a customer’s name, phone, address, floor and plan, to deliver.</li>
<li><b>Customers</b> see a partner’s business name, owner’s first name and phone number.</li>
<li><b>Service providers</b> who work for us: payments (Razorpay), SMS (MSG91), phone notifications (Google Firebase), maps and address lookup (OpenStreetMap or Google Maps), and our hosting provider. They use the data only to provide their service to us.</li>
<li><b>Authorities</b>, when the law requires it.</li></ul>
<p>We don’t sell your personal data and we don’t use it for advertising.</p>
<h2>How long we keep it</h2>
<ul><li>Your account details are kept while your account is open.</li>
<li>When you delete your account, we remove your name, email, address and map position straight away. We keep your phone number and records of plans, deliveries and payments as long as Indian tax and accounting laws require (generally up to 8 years), and then delete them.</li>
<li>Login codes expire after 10 minutes.</li></ul>
<h2>Your rights</h2>
<ul><li>See the data we hold about you, and correct it (most of it you can edit in the app).</li>
<li>Delete your account: in the app (Account → Delete my account) or <a href="/delete-account">on this page</a>.</li>
<li>Withdraw consent, for example by turning off reminders in Account → Notifications, or by deleting your account.</li>
<li>Complain to our grievance officer (below). If you are not satisfied, you can complain to the Data Protection Board of India.</li>
<li>Nominate someone to use these rights for you if you can’t.</li></ul>
<h2>Security</h2><p>Data travels encrypted (https). Bank account numbers and PAN are encrypted in our database, and only JalLink finance staff can see them, with every view recorded.</p>
<h2>Children</h2><p>JalLink is for people aged 18 and over. We don’t knowingly collect data from children.</p>
<h2>Grievance officer</h2>
<p>${S.grievance_name ? esc(S.grievance_name) + '<br>' : ''}${S.grievance_email ? `<a href="mailto:${esc(S.grievance_email)}">${esc(S.grievance_email)}</a><br>` : ''}${S.business_address ? esc(S.business_address) + '<br>' : ''}We reply within 7 days.</p>
<h2>Changes</h2><p>We will tell you in the app before important changes to this policy apply.</p>`),

  '/partner-rules': (S) => layout(S, '/partner-rules', 'Partner rules', `
<h1>JalLink partner rules</h1>${updated(S)}
<p>These rules apply to every business that delivers water through JalLink (“partner”) and to its team. They are part of the <a href="/terms">terms of use</a>. You agree to them when you set up your business.</p>
<h2>Water and jars</h2>
<ul><li>Deliver only clean, sealed 20 litre jars of drinking water.</li>
<li>You are responsible for your water’s quality and for any licence, registration or standard the law requires for your business.</li>
<li>Tell JalLink your real water source.</li></ul>
<h2>Deliveries</h2>
<ul><li>Deliver at the time you offer, the number of bottles shown for each customer that day.</li>
<li>Tap “Delivered” only after the bottles are handed over. The app saves your phone’s location at that moment.</li>
<li>Be on duty in the app while delivering, and turn it off when you stop.</li>
<li>When a customer reports “not received”, reply in the app and bring it the same day if it didn’t reach them. Bottles not delivered by 9 PM go back to the customer’s plan and you are not paid for them. If you say you delivered, JalLink decides.</li>
<li>${esc((S.dispute_flag || {}).count ?? 3)} reports decided for the customer within ${esc((S.dispute_flag || {}).days ?? 30)} days flags your business for review.</li></ul>
<h2>Customers</h2>
<ul><li>Answer new requests within ${esc(S.accept_window_min ?? 60)} minutes (counted between ${hour((S.accept_hours || {}).from ?? 7)} and ${hour((S.accept_hours || {}).to ?? 21)}), or they end by themselves.</li>
<li>Don’t take cash or payments outside JalLink for JalLink customers.</li>
<li>Use customers’ numbers and addresses only to deliver to them. Don’t share them.</li>
<li>Be polite. Abuse of customers is a reason for suspension.</li></ul>
<h2>Prices and money</h2>
<ul><li>You set your price per bottle for each area, and a price for upper floors without a lift. New prices apply to new plans and renewals.</li>
<li>For every bottle delivered you get your price. Payment reaches your wallet ${esc(S.report_window_hours ?? 3)} hours after you mark the delivery, once the customer’s time to report has passed.</li>
<li>JalLink pays the business owner only, to the owner’s bank account. Withdrawals: at least ${rupee(S.withdraw_min_paise ?? 50000)}, up to ${esc(S.withdraw_per_day ?? 1)} a day, no fee.</li>
<li>Owners decide how they pay their team. The app shows who delivered each bottle.</li></ul>
<h2>Team and leave</h2>
<ul><li>The owner is responsible for the team members they add.</li>
<li>Mark leave in the app so stops move to someone else. Missed deliveries are given back to customers.</li>
<li>JalLink may move your deliveries to another partner when you can’t deliver. That partner earns your price for them.</li></ul>
<h2>Stages and referrals</h2>
<ul><li>Stages are counted from all bottles your business has delivered. JalLink sets the stages and rewards and can change them for the future; rewards already reached are kept.</li>
<li>A referral bonus of ${rupee(S.referral_bonus_paise ?? 250000)} is paid to the owner’s wallet when a partner you referred delivers ${esc((S.referral_rule || {}).min_bottles ?? 20)}+ bottles a day on ${esc((S.referral_rule || {}).days ?? 15)} days within their first ${esc((S.referral_rule || {}).within ?? 60)} days.</li>
<li>Bonuses can be taken back if they were reached with fake orders or deliveries.</li></ul>
<h2>Approval and suspension</h2>
<p>JalLink checks every new business before customers can see it. We can pause or close a business that breaks these rules, and we will tell you why. Money already earned for real deliveries is still paid.</p>`),

  '/contact': (S) => layout(S, '/contact', 'Contact', `
<h1>Contact</h1>
<div class="card"><h3>${who(S)}</h3>
${S.business_address ? `<p>${esc(S.business_address)}</p>` : ''}
${S.support_email ? `<p>Email: <a href="mailto:${esc(S.support_email)}">${esc(S.support_email)}</a></p>` : ''}
${phone(S.support_phone) ? `<p>Phone: <a href="tel:${esc(String(S.support_phone).replace(/\s/g, ''))}">${esc(phone(S.support_phone))}</a></p>` : ''}
${phone(S.support_whatsapp) ? `<p>WhatsApp: ${esc(phone(S.support_whatsapp))}</p>` : ''}
${S.business_gstin ? `<p>GSTIN: ${esc(S.business_gstin)}</p>` : ''}
<p>Help is also in the app: Account → Help.</p></div>
${S.grievance_name || S.grievance_email ? `<h2>Grievance officer</h2><p>${esc(S.grievance_name || '')}${S.grievance_email ? `<br><a href="mailto:${esc(S.grievance_email)}">${esc(S.grievance_email)}</a>` : ''}</p>` : ''}`),

  '/delete-account': (S) => layout(S, '/delete-account', 'Delete your account', `
<h1>Delete your JalLink account</h1>
<p><b>In the app:</b> Account → Delete my account.</p>
<p><b>Here:</b> enter your mobile number, and the code we send by SMS.</p>
<div class="card">
<form id="del" novalidate>
<label>Mobile number<input id="ph" inputmode="numeric" maxlength="10" autocomplete="tel" placeholder="98765 43210" required></label>
<label id="cw" hidden>Code from SMS<input id="cd" inputmode="numeric" maxlength="4" autocomplete="one-time-code"></label>
<label id="tw" hidden>Type DELETE to confirm<input id="tx" autocomplete="off"></label>
<p class="msg" id="msg" role="status" aria-live="polite"></p>
<button id="bt" type="submit">Send code</button>
</form></div>
<h2>What happens</h2>
<ul><li>Any running plan ends. Bottles left are lost; plans are not refunded.</li>
<li>Levels and level credit end. Waiting requests are cancelled and not charged.</li>
<li>Your name, email, address and map position are removed straight away.</li>
<li>Your phone number and records of plans, deliveries and payments are kept as long as Indian tax and accounting laws require (generally up to 8 years), then deleted.</li>
<li>If you own a water business, JalLink calls you to settle your wallet and close the business first, within 7 days.</li></ul>`, { script: '/site/delete.js' }),
};

// Size, date and SHA-256 of the test app, worked out again only when the file changes.
let apkInfo = { mtime: 0 };
function testApp() {
  try {
    const st = fs.statSync(APK());
    if (st.mtimeMs !== apkInfo.mtime) {
      const hash = crypto.createHash('sha256').update(fs.readFileSync(APK())).digest('hex');
      let version = '';
      try { version = fs.readFileSync(path.join(DOWNLOAD_DIR, 'version.txt'), 'utf8').trim().slice(0, 40); } catch { /* optional */ }
      apkInfo = { mtime: st.mtimeMs, size: st.size, at: st.mtime, hash, version };
    }
    return apkInfo;
  } catch {
    return null;
  }
}

PAGES['/app'] = (S) => {
  const a = testApp();
  const when = a ? a.at.toLocaleString('en-IN', { day: 'numeric', month: 'long', hour: 'numeric', minute: '2-digit', timeZone: 'Asia/Kolkata' }) : '';
  return layout(S, '/app', 'Test app', a ? `
<h1>JalLink test app</h1>
<p class="lead">For people taking part in the JalLink live test${S.city ? ' in ' + esc(S.city) : ''}. Everyone else: the app comes to Google Play soon.</p>
<div class="card"><p><a class="btn" href="/app/jallink.apk" download>Download the app</a></p>
<p class="small">${a.version ? 'Version ' + esc(a.version) + ' · ' : ''}${(a.size / 1048576).toFixed(1)} MB · ${esc(when)}<br>SHA-256: <code>${a.hash}</code></p></div>
<h2>Install it</h2>
<ol><li>Open this page on your Android phone and tap <b>Download the app</b>.</li>
<li>Open the downloaded file. If Android asks, allow your browser to install apps (Settings → Install unknown apps), then go back and tap <b>Install</b>.</li>
<li>Open JalLink and sign in with your mobile number.</li></ol>
<h2>Good to know</h2>
<ul><li>This is a test version. Plans, deliveries and payments in it are real, but everything made during the test is removed before the public launch.</li>
<li>Found something wrong? Tell us from the app: Account → Help, or ${contactLine(S)}.</li>
<li>When JalLink is on Google Play, uninstall this version and install it from there.</li></ul>` : `
<h1>JalLink test app</h1><p>There is no test version to download right now.</p>`, { hidden: true });
};

async function handle(req, res, url, settings) {
  if (req.method !== 'GET') return false;
  const p = url.pathname.replace(/\/+$/, '') || '/';
  if (p.startsWith('/site/')) {
    const rel = path.normalize(p.slice(6)).replace(/^(\.\.[/\\])+/, '');
    const file = path.join(SITE_DIR, rel);
    if (!file.startsWith(SITE_DIR) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) return false;
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'public, max-age=86400' });
    fs.createReadStream(file).pipe(res);
    return true;
  }
  if (p === '/app/jallink.apk') {
    const a = testApp();
    if (!a) return false;
    res.writeHead(200, { 'Content-Type': 'application/vnd.android.package-archive', 'Content-Length': a.size, 'Content-Disposition': 'attachment; filename="jallink.apk"', 'Cache-Control': 'no-cache', 'X-Content-Type-Options': 'nosniff' });
    fs.createReadStream(APK()).pipe(res);
    return true;
  }
  const page = PAGES[p];
  if (!page) return false;
  // The API root answers JSON to apps and the health checker; browsers get the home page.
  if (p === '/' && !String(req.headers.accept || '').includes('text/html')) return false;
  const html = page(await settings());
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache', 'Content-Security-Policy': CSP, 'X-Content-Type-Options': 'nosniff', 'Referrer-Policy': 'same-origin' });
  res.end(html);
  return true;
}

module.exports = { handle, PAGES };
