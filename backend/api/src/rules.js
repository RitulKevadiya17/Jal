'use strict';
// Pure business rules (no database). Tested on their own in test/rules.test.js.
const { addDays, daysBetween, isoDow } = require('./lib');

// Deliveries a plan needs, and calendar days a schedule needs to deliver them.
function deliveriesNeeded(bottles, perDelivery) { return Math.ceil(bottles / Math.max(1, perDelivery)); }
function scheduleDays(bottles, perDelivery, schedule, weekdays = []) {
  const n = deliveriesNeeded(bottles, perDelivery);
  if (schedule === 'daily') return n;
  if (schedule === 'alternate') return 2 * n - 1;
  const k = Math.max(1, new Set(weekdays).size);
  return Math.ceil(n / k) * 7;
}
// Validity = days the schedule needs + extra days, rounded up to a multiple of 5.
function validDays(bottles, perDelivery, schedule, weekdays, extraDays) {
  return Math.ceil((scheduleDays(bottles, perDelivery, schedule, weekdays) + extraDays) / 5) * 5;
}

// Is `date` a delivery day of this plan by its schedule (ignoring pauses and changes)?
function isScheduleDay(plan, date) {
  if (date < plan.start_date || date > plan.valid_till) return false;
  if (plan.schedule === 'daily') return true;
  if (plan.schedule === 'alternate') return daysBetween(plan.start_date, date) % 2 === 0;
  return (plan.weekdays || []).map(Number).includes(isoDow(date));
}
function pausedOn(pauses, date) {
  return pauses.some((p) => date >= p.from_date && date < addDays(p.from_date, p.days));
}
// Bottles wanted on `date`: a day change wins, a pause gives 0, else the schedule.
function bottlesFor(plan, date, changes, pauses) {
  if (date < plan.start_date || date > plan.valid_till) return 0;
  if (pausedOn(pauses, date)) return 0;
  const ch = changes.find((c) => c.date === date);
  if (ch) return Number(ch.bottles);
  return isScheduleDay(plan, date) ? plan.per_delivery : 0;
}

// The bill for a plan or bulk order. Credit never pays the fee; credit above the bill stays for later.
function bill({ bottles, price, mode, fee, extraPct, credit }) {
  const base = bottles * price;
  const extra = mode === 'benefits' ? Math.round(base * extraPct / 100) : 0;
  const creditUsed = mode === 'benefits' ? Math.min(Math.max(0, credit || 0), base + extra) : 0;
  const amount = base + extra + fee - creditUsed;
  return { base, extra, fee, creditUsed, amount };
}

// Partner price for a customer: upper-floor price from `upperFrom` when there is no lift.
const priceFor = (area, floor, hasLift, upperFrom) => (!hasLift && floor >= upperFrom ? area.price_upper : area.price_normal);

// Accept deadline: `minutes` of time counted only between fromHour and toHour IST.
function acceptDeadline(nowMs, minutes, fromHour, toHour) {
  const IST = 5.5 * 3600e3;
  let t = nowMs + IST; // shifted so UTC getters read IST
  let left = minutes * 60e3;
  for (let guard = 0; guard < 10 && left > 0; guard++) {
    const d = new Date(t);
    const dayStart = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate());
    const open = dayStart + fromHour * 3600e3, close = dayStart + toHour * 3600e3;
    if (t < open) t = open;
    if (t >= close) { t = open + 864e5; continue; }
    const take = Math.min(left, close - t);
    t += take; left -= take;
    if (left > 0) t = open + 864e5;
  }
  return new Date(t - IST);
}

// Stage for lifetime bottles, from the stages setting (sorted by `from`).
function stageFor(bottles, stages) {
  let s = 'silver';
  for (const st of [...stages].sort((a, b) => a.from - b.from)) if (bottles >= st.from) s = st.code;
  return s;
}

module.exports = { deliveriesNeeded, scheduleDays, validDays, isScheduleDay, pausedOn, bottlesFor, bill, priceFor, acceptDeadline, stageFor };
