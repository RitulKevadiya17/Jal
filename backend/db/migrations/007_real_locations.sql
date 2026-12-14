-- 007  Real locations: addresses come from the map (any city/state), partners can serve several named areas.
ALTER TABLE addresses ALTER COLUMN pincode DROP NOT NULL;
ALTER TABLE addresses DROP CONSTRAINT IF EXISTS addresses_pincode_check;
ALTER TABLE addresses ADD CONSTRAINT addresses_pincode_check CHECK (pincode IS NULL OR pincode ~ '^[1-9][0-9]{5}$');
ALTER TABLE addresses ALTER COLUMN state DROP NOT NULL;
ALTER TABLE addresses ALTER COLUMN state DROP DEFAULT;
ALTER TABLE partner_service_areas ADD COLUMN IF NOT EXISTS city TEXT;
-- small cache for address lookups (OpenStreetMap Nominatim allows ~1 request/second)
CREATE TABLE IF NOT EXISTS geo_cache (
  key        TEXT PRIMARY KEY,
  result     JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
