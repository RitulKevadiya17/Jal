'use strict';
// Address from a map pin, and place search. Google Geocoding when GOOGLE_MAPS_KEY is set,
// otherwise OpenStreetMap Nominatim (free; at most 1 request a second; cached).
const geoCache = new Map(); // "lat,lng" rounded to ~10 m -> { at, value }
const GEO_TTL = 30 * 24 * 3600e3;
let nominatimNext = 0; // earliest time for the next Nominatim call (1 per second)
const clean = (v) => (v == null ? '' : String(v).trim());
function fromNominatim(j) {
  const a = j.address || {};
  const society = clean(a.building || a.residential || a.apartments || a.house_name || a.amenity || a.commercial
    || (['building', 'residential', 'apartments', 'house'].includes(j.type) || j.category === 'building' ? j.name : ''));
  return {
    society,
    road: clean(a.road || a.pedestrian || a.street),
    area: clean(a.suburb || a.neighbourhood || a.quarter || a.city_district || a.hamlet || a.village),
    city: clean(a.city || a.town || a.municipality || (a.state_district || '').replace(/ district$/i, '') || a.village || a.county).replace(/ (taluka|tehsil)$/i, ''),
    state: clean(a.state),
    pincode: /^\d{6}$/.test(clean(a.postcode).replace(/\s/g, '')) ? clean(a.postcode).replace(/\s/g, '') : '',
  };
}
function fromGoogle(j) {
  const r = (j.results || [])[0];
  if (!r) return null;
  const pick = (...types) => {
    for (const res of j.results.slice(0, 4)) for (const t of types) {
      const c = (res.address_components || []).find((x) => x.types.includes(t));
      if (c) return c.long_name;
    }
    return '';
  };
  return {
    society: clean(pick('premise', 'subpremise', 'establishment', 'point_of_interest')),
    road: clean(pick('route')),
    area: clean(pick('sublocality_level_2', 'sublocality_level_1', 'sublocality', 'neighborhood')),
    city: clean(pick('locality', 'administrative_area_level_3', 'administrative_area_level_2')),
    state: clean(pick('administrative_area_level_1')),
    pincode: clean(pick('postal_code')),
  };
}
async function reverseGeocode(lat, lng) {
  const key = `${lat.toFixed(4)},${lng.toFixed(4)}`;
  const hit = geoCache.get(key);
  if (hit && Date.now() - hit.at < GEO_TTL) return hit.value;
  let value = null;
  const gkey = process.env.GOOGLE_MAPS_KEY;
  if (gkey) {
    const r = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?latlng=${lat},${lng}&language=en&region=in&key=${encodeURIComponent(gkey)}`,
      { signal: AbortSignal.timeout(8000) });
    const j = await r.json();
    if (j.status === 'OK') value = { ...fromGoogle(j), source: 'google' };
  }
  if (!value) {
    const wait = nominatimNext - Date.now();
    nominatimNext = Math.max(Date.now(), nominatimNext) + 1100;
    if (wait > 0) await new Promise((res) => setTimeout(res, wait));
    const r = await fetch(`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${lat}&lon=${lng}&zoom=18&addressdetails=1&accept-language=en`,
      { headers: { 'User-Agent': 'JalLink/0.2 (water delivery app; https://github.com/RitulKevadiya17/Jal)' }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error('nominatim ' + r.status);
    value = { ...fromNominatim(await r.json()), source: 'openstreetmap' };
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
    const gkey = process.env.GOOGLE_MAPS_KEY;
    if (gkey) {
      const bounds = near ? `&bounds=${nearLat - 0.3},${nearLng - 0.3}|${nearLat + 0.3},${nearLng + 0.3}` : '';
      const r = await fetch(`https://maps.googleapis.com/maps/api/geocode/json?address=${encodeURIComponent(q)}&region=in&components=country:IN&language=en${bounds}&key=${encodeURIComponent(gkey)}`,
        { signal: AbortSignal.timeout(8000) });
      const j = await r.json();
      results = (j.results || []).slice(0, 6).map((x) => {
        const parts = x.formatted_address.split(', ');
        return { title: parts[0], subtitle: parts.slice(1).join(', '), lat: x.geometry.location.lat, lng: x.geometry.location.lng };
      });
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

module.exports = { reverseGeocode, search };
