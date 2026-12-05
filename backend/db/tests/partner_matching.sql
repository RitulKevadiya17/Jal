-- Partner matching test (Bhavnagar). Run after 001-003.
BEGIN;
INSERT INTO users(id, phone, full_name) VALUES
 ('10000000-0000-0000-0000-000000000001','+919876543210','Aarav Patel'),
 ('10000000-0000-0000-0000-000000000002','+919800000001','Ramesh Patel'),
 ('10000000-0000-0000-0000-000000000003','+919800000002','Kiran Shah'),
 ('10000000-0000-0000-0000-000000000004','+919800000003','Far Customer');
INSERT INTO partners(id, owner_user_id, business_name, code, status, rating_avg, rating_count) VALUES
 ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000002','Ramesh Water','JLP0123','active',4.8,128),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000003','Kiran Aqua','JLP0124','active',4.5,40);
-- Ramesh: 2 km circle around Waghawadi Road. Kiran: polygon around Kalanala, capacity 1.
INSERT INTO partner_service_areas(id, partner_id, name, kind, center_lat, center_lng, radius_m, status) VALUES
 ('30000000-0000-0000-0000-000000000001','20000000-0000-0000-0000-000000000001','Waghawadi Road','circle',21.7590,72.1480,2000,'approved');
INSERT INTO partner_service_areas(id, partner_id, name, kind, polygon, max_customers, status) VALUES
 ('30000000-0000-0000-0000-000000000002','20000000-0000-0000-0000-000000000002','Kalanala','polygon',
  '{"type":"Polygon","coordinates":[[[72.140,21.755],[72.160,21.755],[72.160,21.770],[72.140,21.770],[72.140,21.755]]]}', 1, 'approved');
INSERT INTO addresses(id, user_id, line1, city, pincode, lat, lng, floor, is_default) VALUES
 ('40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','Flat 4, Shree Complex','Bhavnagar','364002',21.7600,72.1500,1,true),
 ('40000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000004','Sihor village','Sihor','364240',21.7100,71.9600,0,true);

\echo '--- Aarav (inside both areas): expect 2 partners, both with capacity'
SELECT business_name, distance_m, has_capacity FROM partners_for_point(21.7600, 72.1500) ORDER BY distance_m;

-- Aarav requests Kiran -> Kiran's area (cap 1) becomes full
INSERT INTO partner_connections(user_id, address_id, partner_id, area_id, respond_by)
VALUES ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001',
        '20000000-0000-0000-0000-000000000002','30000000-0000-0000-0000-000000000002', now() + interval '120 minutes');
\echo '--- after one request: Kiran has_capacity should be false'
SELECT business_name, has_capacity FROM partners_for_point(21.7600, 72.1500) ORDER BY business_name;

\echo '--- second open request for the same address must fail'
SAVEPOINT s1;
DO $$ BEGIN
  INSERT INTO partner_connections(user_id, address_id, partner_id, respond_by)
  VALUES ('10000000-0000-0000-0000-000000000001','40000000-0000-0000-0000-000000000001',
          '20000000-0000-0000-0000-000000000001', now() + interval '2 hours');
  RAISE EXCEPTION 'should not reach';
EXCEPTION WHEN unique_violation THEN RAISE NOTICE 'OK: duplicate blocked';
END $$;

\echo '--- Far customer in Sihor: expect 0 rows -> waitlist'
SELECT count(*) AS partners FROM partners_for_point(21.7100, 71.9600);
INSERT INTO area_waitlist(user_id, address_id, lat, lng, pincode)
VALUES ('10000000-0000-0000-0000-000000000004','40000000-0000-0000-0000-000000000002',21.7100,71.9600,'364240');
SELECT pincode, count(*) FROM area_waitlist WHERE notified_at IS NULL GROUP BY pincode;
ROLLBACK;
