-- =====================================================================
-- 003  First connection between a customer and a delivery partner
--      (service areas, partner acceptance, waitlist, live location)
-- =====================================================================
-- Flow (see docs/FIRST_CONNECTION.md):
--   customer pins address -> server finds partners whose service area covers the pin
--   -> customer picks one and pays (payment AUTHORIZED, not captured)
--   -> partner gets a request and must accept before respond_by
--   -> accept: payment captured, subscription active, owner assigns route/rider
--   -> decline / timeout: authorization released, customer picks another partner
--   -> no partner covers the pin: customer joins the area waitlist (admin sees demand)

-- ---------------------------------------------------------------------
-- Service areas: a partner can serve several circles or drawn polygons.
-- Admin approves each area before customers can see the partner there.
-- ---------------------------------------------------------------------
CREATE TABLE partner_service_areas (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id    UUID NOT NULL REFERENCES partners(id) ON DELETE CASCADE,
  name          TEXT NOT NULL,                              -- "Waghawadi Road"
  kind          TEXT NOT NULL CHECK (kind IN ('circle','polygon')),
  center_lat    DOUBLE PRECISION CHECK (center_lat BETWEEN -90 AND 90),
  center_lng    DOUBLE PRECISION CHECK (center_lng BETWEEN -180 AND 180),
  radius_m      INTEGER CHECK (radius_m BETWEEN 200 AND 20000),
  polygon       JSONB,                                       -- GeoJSON Polygon when kind='polygon'
  pincodes      TEXT[] NOT NULL DEFAULT '{}',                -- quick pre-filter
  route_id      UUID REFERENCES routes(id),                  -- default route for new customers here
  max_customers INTEGER CHECK (max_customers > 0),           -- capacity in this area (NULL = no cap)
  status        TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','paused','rejected')),
  approved_by   UUID REFERENCES admin_users(id),
  approved_at   TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (kind <> 'circle'  OR (center_lat IS NOT NULL AND center_lng IS NOT NULL AND radius_m IS NOT NULL)),
  CHECK (kind <> 'polygon' OR polygon IS NOT NULL)
);
CREATE INDEX idx_service_areas_live ON partner_service_areas(partner_id) WHERE status = 'approved';
CREATE INDEX idx_service_areas_pin  ON partner_service_areas USING GIN (pincodes);
CREATE TRIGGER trg_service_areas_upd BEFORE UPDATE ON partner_service_areas FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- Great-circle distance in metres (no PostGIS needed at this scale).
CREATE OR REPLACE FUNCTION distance_m(lat1 DOUBLE PRECISION, lng1 DOUBLE PRECISION,
                                      lat2 DOUBLE PRECISION, lng2 DOUBLE PRECISION)
RETURNS DOUBLE PRECISION LANGUAGE sql IMMUTABLE AS $$
  SELECT 2 * 6371000 * asin(sqrt(
           power(sin(radians(lat2 - lat1) / 2), 2) +
           cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)))
$$;

-- Point-in-polygon (ray casting) for a GeoJSON Polygon's outer ring.
CREATE OR REPLACE FUNCTION point_in_geojson(p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, poly JSONB)
RETURNS BOOLEAN LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
  ring JSONB := poly -> 'coordinates' -> 0;
  n INT := jsonb_array_length(ring);
  i INT; j INT; inside BOOLEAN := false;
  xi DOUBLE PRECISION; yi DOUBLE PRECISION; xj DOUBLE PRECISION; yj DOUBLE PRECISION;
BEGIN
  IF ring IS NULL OR n < 4 THEN RETURN false; END IF;
  j := n - 1;
  FOR i IN 0 .. n - 1 LOOP
    xi := (ring -> i -> 0)::text::double precision;  yi := (ring -> i -> 1)::text::double precision;
    xj := (ring -> j -> 0)::text::double precision;  yj := (ring -> j -> 1)::text::double precision;
    IF ((yi > p_lat) <> (yj > p_lat)) AND (p_lng < (xj - xi) * (p_lat - yi) / (yj - yi) + xi) THEN
      inside := NOT inside;
    END IF;
    j := i;
  END LOOP;
  RETURN inside;
END $$;

-- ---------------------------------------------------------------------
-- The connection request: created when the customer pays for a plan
-- with a partner; the partner must accept before respond_by.
-- ---------------------------------------------------------------------
CREATE TABLE partner_connections (
  id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id        UUID NOT NULL REFERENCES users(id),
  address_id     UUID NOT NULL REFERENCES addresses(id),
  partner_id     UUID NOT NULL REFERENCES partners(id),
  area_id        UUID REFERENCES partner_service_areas(id),
  order_id       UUID REFERENCES orders(id),                 -- payment held (authorized) on this order
  status         TEXT NOT NULL DEFAULT 'requested'
                 CHECK (status IN ('requested','accepted','declined','expired','cancelled','ended')),
  distance_m     INTEGER,
  requested_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  respond_by     TIMESTAMPTZ NOT NULL,
  responded_at   TIMESTAMPTZ,
  responded_by   UUID REFERENCES partner_members(id),
  decline_reason TEXT CHECK (decline_reason IN ('outside_area','capacity_full','floor_not_served','other') OR decline_reason IS NULL),
  route_id       UUID REFERENCES routes(id),                 -- set by the owner on accept
  rider_member_id UUID REFERENCES partner_members(id),
  first_delivery_on DATE,
  ended_at       TIMESTAMPTZ,
  end_reason     TEXT,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
  CHECK (status <> 'accepted' OR responded_at IS NOT NULL)
);
-- A customer address has at most one open or live partner at a time.
CREATE UNIQUE INDEX uq_live_connection ON partner_connections(user_id, address_id)
  WHERE status IN ('requested','accepted');
CREATE INDEX idx_connections_partner_pending ON partner_connections(partner_id, respond_by) WHERE status = 'requested';

-- ---------------------------------------------------------------------
-- No partner covers the address yet: record the demand.
-- ---------------------------------------------------------------------
CREATE TABLE area_waitlist (
  id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id      UUID NOT NULL REFERENCES users(id),
  address_id   UUID NOT NULL REFERENCES addresses(id),
  lat          DOUBLE PRECISION NOT NULL,
  lng          DOUBLE PRECISION NOT NULL,
  pincode      TEXT,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  notified_at  TIMESTAMPTZ,                                  -- told "a partner now serves you"
  UNIQUE (user_id, address_id)
);
CREATE INDEX idx_waitlist_open ON area_waitlist(pincode) WHERE notified_at IS NULL;

-- ---------------------------------------------------------------------
-- Rider location while ON DUTY only (live ETA, proof, admin trace).
-- Kept 30 days (setting), then purged by a job.
-- ---------------------------------------------------------------------
CREATE TABLE location_pings (
  id              BIGSERIAL PRIMARY KEY,
  member_id       UUID NOT NULL REFERENCES partner_members(id),
  duty_session_id BIGINT NOT NULL REFERENCES duty_sessions(id),
  lat             DOUBLE PRECISION NOT NULL,
  lng             DOUBLE PRECISION NOT NULL,
  accuracy_m      REAL,
  speed_mps       REAL,
  recorded_at     TIMESTAMPTZ NOT NULL,
  received_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_pings_member_time ON location_pings(member_id, recorded_at DESC);

-- ---------------------------------------------------------------------
-- Partners that can serve a point, best first. Used by "Find Delivery Partner".
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION partners_for_point(p_lat DOUBLE PRECISION, p_lng DOUBLE PRECISION, p_floor SMALLINT DEFAULT 0)
RETURNS TABLE (partner_id UUID, area_id UUID, business_name TEXT, distance_m INTEGER,
               rating_avg NUMERIC, rating_count INTEGER, has_capacity BOOLEAN)
LANGUAGE sql STABLE AS $$
  WITH covering AS (
    SELECT a.*, p.business_name, p.rating_avg, p.rating_count, p.accepting_new,
           CASE WHEN a.kind = 'circle' THEN distance_m(p_lat, p_lng, a.center_lat, a.center_lng)
                ELSE NULL END AS d_center
    FROM partner_service_areas a
    JOIN partners p ON p.id = a.partner_id
    WHERE a.status = 'approved' AND p.status = 'active'
      AND ( (a.kind = 'circle'  AND distance_m(p_lat, p_lng, a.center_lat, a.center_lng) <= a.radius_m)
         OR (a.kind = 'polygon' AND point_in_geojson(p_lat, p_lng, a.polygon)) )
  ), load AS (
    SELECT area_id, count(*) AS live
    FROM partner_connections WHERE status IN ('requested','accepted') GROUP BY area_id
  )
  SELECT DISTINCT ON (c.partner_id)
         c.partner_id, c.id, c.business_name,
         COALESCE(c.d_center, 0)::int,
         c.rating_avg, c.rating_count,
         c.accepting_new AND (c.max_customers IS NULL OR COALESCE(l.live, 0) < c.max_customers)
  FROM covering c LEFT JOIN load l ON l.area_id = c.id
  ORDER BY c.partner_id, COALESCE(c.d_center, 0)
$$;

-- ---------------------------------------------------------------------
-- Admin-editable rules for this flow.
-- ---------------------------------------------------------------------
INSERT INTO settings(key, value, description) VALUES
 ('partner_accept_window_min', '120',  'Minutes a partner has to accept a new customer before the request expires'),
 ('partner_auto_accept',       'false','Accept new customers automatically when inside an approved area and under capacity'),
 ('delivery_geofence_m',       '150',  'Rider must be within this distance of the pin to mark delivered (else flagged)'),
 ('rider_ping_seconds',        '30',   'How often the rider app sends location while on duty'),
 ('location_retention_days',   '30',   'Rider location history kept for this many days'),
 ('first_delivery_min_hours',  '12',   'Earliest first delivery = accepted time + this many hours (and after the 8 PM cut-off)')
ON CONFLICT (key) DO NOTHING;
