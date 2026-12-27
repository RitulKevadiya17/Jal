'use strict';
const assert = require('assert');
const R = require('../src/rules');
// validity formula (agreed): days needed + 30, rounded up to 5
assert.strictEqual(R.validDays(14, 1, 'daily', [], 30), 45);
assert.strictEqual(R.validDays(14, 1, 'alternate', [], 30), 60);
assert.strictEqual(R.validDays(28, 1, 'daily', [], 30), 60);
assert.strictEqual(R.validDays(28, 1, 'alternate', [], 30), 85);
assert.strictEqual(R.validDays(28, 1, 'weekdays', [1, 3, 5, 7], 30), 80);
assert.strictEqual(R.validDays(28, 2, 'daily', [], 30), 45);
// schedule
const plan = { start_date: '2027-01-01', valid_till: '2027-02-14', schedule: 'alternate', weekdays: [], per_delivery: 1 };
assert.strictEqual(R.bottlesFor(plan, '2027-01-01', [], []), 1);
assert.strictEqual(R.bottlesFor(plan, '2027-01-02', [], []), 0);
assert.strictEqual(R.bottlesFor(plan, '2027-01-03', [], []), 1);
assert.strictEqual(R.bottlesFor(plan, '2027-01-02', [{ date: '2027-01-02', bottles: 2 }], []), 2);
assert.strictEqual(R.bottlesFor(plan, '2027-01-05', [], [{ from_date: '2027-01-04', days: 3 }]), 0);
assert.strictEqual(R.bottlesFor(plan, '2027-01-07', [], [{ from_date: '2027-01-04', days: 3 }]), 1);
// bills (₹23 × 28, fee ₹10, 15%)
assert.deepStrictEqual(R.bill({ bottles: 28, price: 2300, mode: 'direct', fee: 1000, extraPct: 15, credit: 500 }), { base: 64400, extra: 0, fee: 1000, creditUsed: 0, amount: 65400 });
assert.deepStrictEqual(R.bill({ bottles: 28, price: 2300, mode: 'benefits', fee: 1000, extraPct: 15, credit: 14000 }), { base: 64400, extra: 9660, fee: 1000, creditUsed: 14000, amount: 61060 });
assert.deepStrictEqual(R.bill({ bottles: 28, price: 2300, mode: 'benefits', fee: 1000, extraPct: 15, credit: 99999 }).amount, 1000);
// accept deadline: 1 hour between 7 and 21 IST
const at = (s) => new Date(s).getTime();
assert.strictEqual(R.acceptDeadline(at('2027-01-01T19:15:00+05:30'), 60, 7, 21).toISOString(), new Date('2027-01-01T20:15:00+05:30').toISOString());
assert.strictEqual(R.acceptDeadline(at('2027-01-01T20:30:00+05:30'), 60, 7, 21).toISOString(), new Date('2027-01-02T07:30:00+05:30').toISOString());
assert.strictEqual(R.acceptDeadline(at('2027-01-01T23:00:00+05:30'), 60, 7, 21).toISOString(), new Date('2027-01-02T08:00:00+05:30').toISOString());
// stages
const st = [{ code: 'gold', from: 5101 }, { code: 'platinum', from: 15001 }, { code: 'jallink', from: 30001 }];
assert.strictEqual(R.stageFor(4320, st), 'silver'); assert.strictEqual(R.stageFor(5101, st), 'gold'); assert.strictEqual(R.stageFor(30001, st), 'jallink');
// Address from Google's reverse answer (shape of a real Surat answer, Dec 2026)
{
  const { fromGoogle } = require('../src/services/geo');
  const comp = (name, ...types) => ({ long_name: name, types: [...types, 'political'].filter((x, i, a) => a.indexOf(x) === i) });
  const tail = [comp('Pramukh Darshan Society', 'sublocality_level_2', 'sublocality'), comp('Dabholi', 'sublocality_level_1', 'sublocality'), comp('Surat', 'locality'), comp('Gujarat', 'administrative_area_level_1'), { long_name: '395004', types: ['postal_code'] }];
  const res = (premise, lat, lng, types = ['premise']) => ({ types, geometry: { location: { lat, lng } }, address_components: [{ long_name: premise, types: ['premise'] }, { long_name: 'Ved Road', types: ['route'] }, ...tail] });
  const pinLat = 21.23836, pinLng = 72.81731;
  const descriptor = { landmarks: [{ display_name: { text: 'Tulsi Residency' }, spatial_relationship: 'BESIDE', straight_line_distance_meters: 4, types: ['apartment_building'] }, { display_name: { text: 'Krishna Arcade' }, spatial_relationship: 'NEAR', straight_line_distance_meters: 74, types: ['premise'] }],
    areas: [{ display_name: { text: 'Pramukh Darshan Society' }, containment: 'WITHIN' }, { display_name: { text: 'Dabholi' }, containment: 'WITHIN' }] };
  // The pin is on "Block-B": a block is not the building's name. The title is the named building, the block is kept apart.
  let a = fromGoogle({ results: [res('Block-B', pinLat, pinLng + 0.0001), res('Tulsi Residency', pinLat, pinLng), res('B-902', pinLat + 0.0002, pinLng)], address_descriptor: descriptor }, pinLat, pinLng);
  assert.strictEqual(a.society, 'Tulsi Residency');
  assert.strictEqual(a.wing, 'Block-B');
  assert.strictEqual(a.area, 'Dabholi');
  assert.strictEqual(a.pincode, '395004');
  assert.deepStrictEqual(a.landmarks, ['Near Krishna Arcade'], 'the building itself is not its own landmark');
  assert.deepStrictEqual(a.areas, ['Pramukh Darshan Society', 'Dabholi']);
  assert.ok(!a.premises.some((p) => p.name === 'Block-B' || p.name === 'B-902'), 'blocks and flat numbers are not buildings');
  // A building 300 m away never becomes the title; with nothing at the pin, the landmark right beside it does.
  a = fromGoogle({ results: [res('Far Heights', pinLat + 0.003, pinLng)], address_descriptor: descriptor }, pinLat, pinLng);
  assert.strictEqual(a.society, 'Tulsi Residency');
  a = fromGoogle({ results: [res('Far Heights', pinLat + 0.003, pinLng)] }, pinLat, pinLng);
  assert.strictEqual(a.society, '');
  assert.strictEqual(a.road, 'Ved Road, Pramukh Darshan Society');
  assert.strictEqual(a.locality, 'Pramukh Darshan Society');
}
{
  const { buildings } = require('../src/services/geo');
  buildings(21.2384, 72.8173, [{ name: 'Tulsi Residency', lat: 21.2384, lng: 72.8173 }, { name: 'm/s. Envision Energy india private limited', lat: 21.2384, lng: 72.8173 }, { name: 'Ashish’s home', lat: 21.2385, lng: 72.8173 }, { name: 'Block-B', lat: 21.2384, lng: 72.8174 }])
    .then((b) => { assert.deepStrictEqual(b.map((x) => x.name), ['Tulsi Residency']); console.log('RULES OK'); });
}
