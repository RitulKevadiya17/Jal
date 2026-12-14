-- 008  Manual addresses (no GPS): partners serve areas identified by name + city + pincode,
--      customers are matched to partners by their address pincode.
ALTER TABLE partner_service_areas DROP CONSTRAINT IF EXISTS partner_service_areas_kind_check;
ALTER TABLE partner_service_areas ADD CONSTRAINT partner_service_areas_kind_check CHECK (kind IN ('circle','polygon','pincode'));
ALTER TABLE partner_service_areas ADD CONSTRAINT partner_service_areas_pincode_kind CHECK (kind <> 'pincode' OR cardinality(pincodes) > 0);
CREATE INDEX IF NOT EXISTS idx_service_area_pincodes ON partner_service_areas USING gin (pincodes);
ALTER TABLE addresses ALTER COLUMN lat DROP NOT NULL;
ALTER TABLE addresses ALTER COLUMN lng DROP NOT NULL;
ALTER TABLE area_waitlist ALTER COLUMN lat DROP NOT NULL;
ALTER TABLE area_waitlist ALTER COLUMN lng DROP NOT NULL;
