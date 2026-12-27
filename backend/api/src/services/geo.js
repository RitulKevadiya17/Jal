'use strict';
// Address from a map pin, and place search. Google Geocoding when GOOGLE_MAPS_KEY is set,
// otherwise OpenStreetMap Nominatim (free; at most 1 request a second; cached).
const geoCache = new Map(); // "lat,lng" rounded to ~10 m -> { at, value }
const GEO_TTL = 30 * 24 * 3600e3;
let nominatimNext = 0; // earliest time for the next Nominatim call (1 per second)
const clean = (v) => (v == null ? '' : String(v).trim());
const UA = { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' };
// Nominatim allows one request a second from us; calls wait their turn.
async function nominatim(path) {
  const wait = nominatimNext - Date.now();
  nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
  if (wait > 0) await new Promise((res) => setTimeout(res, wait));
  const r = await fetch(`https://nominatim.openstreetmap.org/${path}`, { headers: UA, signal: AbortSignal.timeout(8000) });
  if (!r.ok) throw new Error('nominatim ' + r.status);
  return r.json();
}

// Overpass (OpenStreetMap data search): named places near a point. Free and shared, so results are
// cached and every call is short; on any problem the caller gets an empty list.
const overpassCache = new Map();
async function overpass(key, query) {
  const hit = overpassCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  const url = process.env.OVERPASS_URL || 'https://overpass-api.de/api/interpreter';
  const r = await fetch(url, { method: 'POST', headers: { ...UA, 'Content-Type': 'application/x-www-form-urlencoded' },
    body: 'data=' + encodeURIComponent(query), signal: AbortSignal.timeout(7000) });
  if (!r.ok) throw new Error('overpass ' + r.status);
  const value = (await r.json()).elements || [];
  if (overpassCache.size > 3000) overpassCache.delete(overpassCache.keys().next().value);
  overpassCache.set(key, { at: Date.now(), value });
  return value;
}
const distM = (lat1, lng1, lat2, lng2) => {
  const R = 6371000, toR = Math.PI / 180;
  const dLat = (lat2 - lat1) * toR, dLng = (lng2 - lng1) * toR;
  const x = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * toR) * Math.cos(lat2 * toR) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.sqrt(x));
};
const nameOf = (tags) => clean((tags && (tags['name:en'] || tags.name)) || '');
function nearestNames(elements, lat, lng, limit) {
  const seen = new Set(), out = [];
  const rows = elements.map((e) => ({ name: nameOf(e.tags), lat: e.lat ?? e.center?.lat, lng: e.lon ?? e.center?.lon }))
    .filter((e) => e.name && e.name.length <= 60 && e.lat != null)
    .map((e) => ({ ...e, d: distM(lat, lng, e.lat, e.lng) })).sort((a, b) => a.d - b.d);
  for (const e of rows) {
    const k = e.name.toLowerCase();
    if (seen.has(k)) continue;
    seen.add(k);
    out.push({ name: e.name, distanceM: Math.round(e.d) });
    if (out.length >= limit) break;
  }
  return out;
}

/// Well-known places within about 500 m, nearest first, for the "Landmark" field.
async function landmarks(lat, lng) {
  const at = `${lat},${lng}`;
  const q = `[out:json][timeout:6];(
nwr(around:500,${at})["name"]["amenity"~"^(place_of_worship|school|college|university|hospital|clinic|bank|bus_station|marketplace|cinema|fuel|police|post_office|community_centre|library)$"];
nwr(around:500,${at})["name"]["shop"~"^(mall|supermarket|department_store)$"];
nwr(around:500,${at})["name"]["leisure"~"^(park|garden|stadium|sports_centre)$"];
nwr(around:500,${at})["name"]["tourism"~"^(attraction|hotel|museum)$"];
);out center 60;`;
  try {
    return nearestNames(await overpass(`lm|${lat.toFixed(3)},${lng.toFixed(3)}`, q), lat, lng, 5);
  } catch (e) { console.error('landmarks', e.message); return []; }
}

/// Area names around a point (about 1.5 km), nearest first. Only used without Google's area answer.
async function areasNear(lat, lng) {
  const q = `[out:json][timeout:6];node(around:1500,${lat},${lng})["place"~"^(suburb|neighbourhood|quarter)$"]["name"];out 40;`;
  try {
    return nearestNames(await overpass(`ar|${lat.toFixed(2)},${lng.toFixed(2)}`, q), lat, lng, 12);
  } catch (e) { console.error('areas near', e.message); return []; }
}

function fromNominatim(j) {
  const a = j.address || {};
  const society = clean(a.building || a.residential || a.apartments || a.house_name || a.amenity || a.commercial
    || (['building', 'residential', 'apartments', 'house'].includes(j.type) || j.category === 'building' ? j.name : ''));
  return {
    society,
    road: clean(a.road || a.pedestrian || a.street),
    area: clean(a.suburb || a.neighbourhood || a.quarter || a.city_block || a.city_district || a.hamlet || a.village || a.locality),
    city: clean(a.city || a.town || a.municipality || (a.state_district || '').replace(/ district$/i, '') || a.village || a.county).replace(/ (taluka|tehsil)$/i, ''),
    state: clean(a.state),
    pincode: /^\d{6}$/.test(clean(a.postcode).replace(/\s/g, '')) ? clean(a.postcode).replace(/\s/g, '') : '',
  };
}
// Google's reverse answer: several results, most specific first, each with its own position.
// - A building number ("1010", "B-902") is not a society name.
// - A block or wing ("Block-B", "Wing C", "Tower 3") is part of a society: it goes to `wing`, and the
//   society name comes from the next named building.
// - Only buildings within about 40 m of the pin count, so a neighbour's building never becomes the title.
// India answers also carry "address descriptors": landmarks around the pin ("Beside Tulsi Residency")
// and the areas it sits in, at no extra cost.
const NUMERIC = /^[\d\s\-/,.#]+$/;
const BLOCK = /^(?:(?:block|wing|tower|bldg\.?|building|blk)\s*[-:.]?\s*[a-z0-9]{1,3}|[a-z]{1,2}\s*[-:]?\s*(?:block|wing|tower))$/i;
const UNIT = /^[a-z]{0,2}\s*[-/]?\s*\d{2,5}[a-z]?$/i; // "B-902", "A 204", "1010": a flat, not a building
const named = (v) => !!v && v.length >= 3 && !NUMERIC.test(v) && !UNIT.test(v);
const RELATION = { BESIDE: 'Beside', NEAR: 'Near', WITHIN: 'Inside', ACROSS_THE_ROAD: 'Opposite', DOWN_THE_ROAD: 'Down the road from', AROUND_THE_CORNER: 'Around the corner from', BEHIND: 'Behind' };
const AREA_TYPES = /\b(society|residency|apartment|apartments|nagar|park|complex|heights|enclave|township|colony|vihar|vatika|homes|avenue|soc)\b/i;
function fromGoogle(j, lat, lng) {
  const all = j.results || [];
  if (!all.length) return null;
  const results = all.slice(0, 8);
  const near = (res, m) => lat == null || !res.geometry?.location || distM(lat, lng, res.geometry.location.lat, res.geometry.location.lng) <= m;
  const pick = (types, ok = () => true, from = results) => {
    for (const t of types) for (const res of from) {
      const c = (res.address_components || []).find((x) => x.types.includes(t));
      if (c && ok(clean(c.long_name))) return clean(c.long_name);
    }
    return '';
  };
  const area = pick(['sublocality_level_1', 'sublocality', 'sublocality_level_2', 'neighborhood']);
  const locality = pick(['sublocality_level_2', 'sublocality_level_3', 'neighborhood'], (v) => named(v) && v.toLowerCase() !== area.toLowerCase());
  const close = results.filter((r) => near(r, 40));
  const wing = pick(['premise', 'subpremise'], (v) => BLOCK.test(v), close.slice(0, 2));
  const building = (v) => named(v) && !BLOCK.test(v);
  let society = pick(['premise'], building, close) || pick(['establishment', 'point_of_interest'], building, close.slice(0, 1));
  const d = j.address_descriptor || {};
  const lm = (d.landmarks || []).map((l) => ({ name: clean(l.display_name?.text), rel: l.spatial_relationship || 'NEAR', m: Math.round(l.straight_line_distance_meters || 0), types: l.types || [] }))
    .filter((l) => named(l.name) && !BLOCK.test(l.name));
  // No named building at the pin: a landmark the pin is right beside, if it is a building people live in.
  if (!society) {
    const b = lm.find((l) => ['BESIDE', 'WITHIN'].includes(l.rel) && l.m <= 30 && (l.types.some((x) => /apartment|housing|condominium|premise|residential/.test(x)) || AREA_TYPES.test(l.name)));
    if (b) society = b.name;
  }
  const route = pick(['route'], (v) => named(v) && !/^unnamed/i.test(v));
  const road = [route, locality].filter(Boolean).filter((v) => v.toLowerCase() !== society.toLowerCase()).join(', ').slice(0, 80);
  const pin = pick(['postal_code'], (v) => /^\d{6}$/.test(v.replace(/\s/g, ''))).replace(/\s/g, '');
  // Buildings named in the answer, with their positions (for "Not your building?").
  const premises = [];
  for (const r of results) {
    const c = (r.address_components || []).find((x) => x.types.includes('premise'));
    const at = r.geometry?.location;
    if (c && at && building(clean(c.long_name))) premises.push({ name: clean(c.long_name), lat: at.lat, lng: at.lng });
  }
  const landmarks = lm.filter((l) => l.name.toLowerCase() !== society.toLowerCase())
    .map((l) => `${RELATION[l.rel] || 'Near'} ${l.name}`).slice(0, 5);
  const areas = (d.areas || []).map((x) => clean(x.display_name?.text)).filter((v) => named(v) && v.toLowerCase() !== society.toLowerCase());
  return {
    society, wing, locality, road, area,
    city: pick(['locality', 'administrative_area_level_3', 'administrative_area_level_2']),
    state: pick(['administrative_area_level_1']),
    pincode: pin, landmarks, areas, premises,
  };
}

// Google costs money past its free monthly allowance. Each kind of call stops for the day at
// GOOGLE_DAILY_CAP (default 2,000, about 60,000 a month: inside the 70,000 free for address and
// search calls) and the free map answers instead. Nearby buildings are a "Pro" call with 35,000 free
// a month, so they stop at GOOGLE_NEARBY_DAILY_CAP (default 1,000, about 30,000 a month).
const capDay = { day: '', n: {} };
function googleAllowed(kind) {
  if (!process.env.GOOGLE_MAPS_KEY) return false;
  const day = new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10); // India's day
  if (capDay.day !== day) { capDay.day = day; capDay.n = {}; }
  const cap = Number((kind === 'nearby' && process.env.GOOGLE_NEARBY_DAILY_CAP) || (kind === 'nearby' ? 1000 : process.env.GOOGLE_DAILY_CAP || 2000));
  const n = capDay.n[kind] || 0;
  capDay.n[kind] = n + 1;
  if (n === cap) console.error(`google ${kind}: daily cap of ${cap} reached, using the free map until midnight`);
  return n < cap;
}
const googleUsage = () => ({ day: capDay.day, ...capDay.n });

async function reverseGeocode(lat, lng) {
  const key = `${lat.toFixed(4)},${lng.toFixed(4)}`;
  const hit = geoCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  let value = null;
  if (googleAllowed('reverse')) {
    try {
      const r = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?latlng=${lat},${lng}&language=en&region=in&extra_computations=ADDRESS_DESCRIPTORS&key=${encodeURIComponent(process.env.GOOGLE_MAPS_KEY)}`,
        { signal: AbortSignal.timeout(8000) });
      const j = await r.json();
      if (j.status === 'OK') value = { ...fromGoogle(j, lat, lng), source: 'google' };
      else if (j.status !== 'ZERO_RESULTS') console.error('google reverse', j.status, j.error_message || '');
    } catch (e) { console.error('google reverse', e.message); }
  }
  if (!value) {
    const wait = nominatimNext - Date.now();
    nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
    if (wait > 0) await new Promise((res) => setTimeout(res, wait));
    const r = await fetch(`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&zoom=18&addressdetails=1&accept-language=en`,
      { headers: { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error('nominatim ' + r.status);
    value = { ...fromNominatim(await r.json()), wing: '', locality: '', landmarks: null, areas: [], premises: [], source: 'openstreetmap' };
    // Building-level answers often lack the area or pincode in Indian cities: ask once more at
    // neighbourhood level and fill only what is missing.
    if (!value.area || !value.pincode) {
      try {
        const wide = fromNominatim(await nominatim(`reverse?format=jsonv2&lat=${lat}&lon=${lng}&zoom=14&addressdetails=1&accept-language=en`));
        value.area = value.area || wide.area;
        value.pincode = value.pincode || wide.pincode;
        value.city = value.city || wide.city;
      } catch (e) { console.error('reverse geocode (wide)', e.message); }
    }
  }
  value.label = [value.society, value.road, value.area, value.city, value.pincode].filter(Boolean).filter((x, i, all) => all.indexOf(x) === i).join(', ');
  if (geoCache.size > 5000) geoCache.delete(geoCache.keys().next().value);
  geoCache.set(key, { at: Date.now(), value });
  return value;
}

const searchCache = new Map();
async function search(query) {
  const q = String(query.q || '').trim().slice(0, 120);
  if (q.length < 3) return { results: [], error: 'Type at least 3 letters' };
  const nearLat = Number(query.lat), nearLng = Number(query.lng);
  const near = isFinite(nearLat) && isFinite(nearLng) && (nearLat || nearLng);
  const key = `${q.toLowerCase()}|${near ? nearLat.toFixed(2) + ',' + nearLng.toFixed(2) : ''}`;
  const hit = searchCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  let results = [];
  try {
    if (googleAllowed('autocomplete')) {
      // Places autocomplete: societies, buildings and shops as the person types. A pick costs one
      // more call (placeLocation) for its map position; the session token groups the two.
      const body = { input: q, includedRegionCodes: ['in'], languageCode: 'en', regionCode: 'in' };
      if (near) body.locationBias = { circle: { center: { latitude: nearLat, longitude: nearLng }, radius: 25000 } };
      if (query.session) body.sessionToken = String(query.session).slice(0, 64);
      const r = await fetch('https://places.googleapis.com/v1/places:autocomplete', {
        method: 'POST', signal: AbortSignal.timeout(8000),
        headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': process.env.GOOGLE_MAPS_KEY },
        body: JSON.stringify(body),
      });
      const j = await r.json();
      if (!r.ok) throw new Error('google autocomplete ' + r.status + ' ' + (j.error?.message || ''));
      results = (j.suggestions || []).map((s) => s.placePrediction).filter(Boolean).slice(0, 6).map((p) => ({
        title: clean(p.structuredFormat?.mainText?.text || p.text?.text),
        subtitle: clean(p.structuredFormat?.secondaryText?.text || ''),
        placeId: p.placeId,
      })).filter((x) => x.title && x.placeId);
      const value = { results };
      searchCache.set(key, { at: Date.now() - GEO_TTL + 6 * 3600e3, value }); // keep a few hours only
      return value;
    } else {
      const wait = nominatimNext - Date.now();
      nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
      if (wait > 0) await new Promise((res) => setTimeout(res, wait));
      const box = near ? `&viewbox=${nearLng - 0.3},${nearLat + 0.3},${nearLng + 0.3},${nearLat - 0.3}` : '';
      const r = await fetch(`https://nominatim.openstreetmap.org/search?format=jsonv2&q=${encodeURIComponent(q)}&countrycodes=in&addressdetails=1&limit=6&accept-language=en${box}`,
        { headers: { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' }, signal: AbortSignal.timeout(8000) });
      if (!r.ok) throw new Error('nominatim ' + r.status);
      results = (await r.json()).map((x) => {
        const a = fromNominatim(x);
        const title = clean(x.name) || a.society || a.road || a.area || a.city;
        const subtitle = [a.road, a.area, a.city, a.pincode].filter(Boolean).filter((v) => v !== title).join(', ');
        return { title, subtitle, lat: Number(x.lat), lng: Number(x.lon) };
      }).filter((x) => x.title);
    }
  } catch (e) {
    console.error('place search failed', e.message);
    return { results: [], error: 'Search is not available right now. Move the map to your building instead.' };
  }
  const value = { results };
  if (searchCache.size > 2000) searchCache.delete(searchCache.keys().next().value);
  searchCache.set(key, { at: Date.now(), value });
  return value;
}

/// Map position of a place picked from search (Google place id).
async function placeLocation(id, session) {
  if (!/^[A-Za-z0-9_-]{10,300}$/.test(String(id || ''))) return null;
  if (!googleAllowed('details')) return null;
  const qs = session ? `?sessionToken=${encodeURIComponent(String(session).slice(0, 64))}` : '';
  const r = await fetch(`https://places.googleapis.com/v1/places/${id}${qs}`, {
    signal: AbortSignal.timeout(8000),
    headers: { 'X-Goog-Api-Key': process.env.GOOGLE_MAPS_KEY, 'X-Goog-FieldMask': 'location' },
  });
  const j = await r.json();
  if (!r.ok || !j.location) { console.error('google place', r.status, j.error?.message || ''); return null; }
  return { lat: j.location.latitude, lng: j.location.longitude };
}

/// Buildings people live in around a pin, nearest first, for "Not your building? Pick it": the ones the
/// address answer named, plus Google's nearby search for flats and societies (about 150 m).
const RESIDENTIAL = ['apartment_building', 'apartment_complex', 'condominium_complex', 'housing_complex'];
const nearbyCache = new Map();
// Offices and shops listed as buildings, and "Ashish's home"-style pins: not a building to deliver to.
const NOT_HOME = /\b(pvt|private|limited|ltd|llp|m\/s|office|services|enterprises?|traders?|agency)\b|['’]s (home|house)\b/i;
async function buildings(lat, lng, premises = []) {
  const key = `${lat.toFixed(4)},${lng.toFixed(4)}`;
  let found = nearbyCache.get(key);
  if (!found || Date.now() - found.at > GEO_TTL) {
    let list = [];
    if (googleAllowed('nearby')) {
      try {
        const r = await fetch('https://places.googleapis.com/v1/places:searchNearby', {
          method: 'POST', signal: AbortSignal.timeout(6000),
          headers: { 'Content-Type': 'application/json', 'X-Goog-Api-Key': process.env.GOOGLE_MAPS_KEY, 'X-Goog-FieldMask': 'places.displayName,places.location' },
          body: JSON.stringify({ includedTypes: RESIDENTIAL, maxResultCount: 12, rankPreference: 'DISTANCE', languageCode: 'en', regionCode: 'in',
            locationRestriction: { circle: { center: { latitude: lat, longitude: lng }, radius: 150 } } }),
        });
        const j = await r.json();
        if (!r.ok) throw new Error(r.status + ' ' + (j.error?.message || ''));
        list = (j.places || []).map((p) => ({ name: clean(p.displayName?.text), lat: p.location?.latitude, lng: p.location?.longitude }));
      } catch (e) { console.error('google nearby', e.message); }
      found = { at: Date.now(), list };
      if (nearbyCache.size > 5000) nearbyCache.delete(nearbyCache.keys().next().value);
      nearbyCache.set(key, found);
    } else found = { list: [] };
  }
  const seen = new Set(), out = [];
  for (const b of [...premises, ...found.list]
    .filter((b) => b.name && b.lat != null && named(b.name) && !BLOCK.test(b.name) && b.name.length <= 40 && !NOT_HOME.test(b.name))
    .map((b) => ({ ...b, distanceM: Math.round(distM(lat, lng, b.lat, b.lng)) }))
    .filter((b) => b.distanceM <= 200).sort((a, b) => a.distanceM - b.distanceM)) {
    const k = b.name.toLowerCase().replace(/[^a-z0-9]/g, '');
    if (seen.has(k)) continue;
    seen.add(k);
    out.push(b);
    if (out.length >= 8) break;
  }
  return out;
}

module.exports = { reverseGeocode, search, landmarks, areasNear, placeLocation, buildings, googleUsage, fromGoogle };
