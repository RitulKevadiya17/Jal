-- Map tiles used by the app. OpenStreetMap's free tiles are only for testing; before launch put a
-- tile service here (for example MapTiler, Stadia Maps or Thunderforest) from Admin → Settings → App map.
INSERT INTO settings(key, value, label, grp) VALUES
 ('map_tile_url',     '"https://tile.openstreetmap.org/{z}/{x}/{y}.png"', 'Map tile address (https, with {z} {x} {y})', 'app'),
 ('map_attribution',  '"© OpenStreetMap contributors"', 'Map credit line shown on the map', 'app'),
 ('map_max_zoom',     '19', 'Map closest zoom', 'app')
ON CONFLICT (key) DO NOTHING;
