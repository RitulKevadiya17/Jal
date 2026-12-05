-- =====================================================================
-- 004  Functions used by the API
-- =====================================================================

-- Is a subscription due on a given day according to its schedule?
CREATE OR REPLACE FUNCTION schedule_due(s schedules, d DATE) RETURNS BOOLEAN LANGUAGE sql IMMUTABLE AS $$
  SELECT d >= s.effective_from AND (s.effective_to IS NULL OR d <= s.effective_to) AND
         CASE s.frequency
           WHEN 'daily'     THEN true
           WHEN 'alternate' THEN ((d - s.effective_from) % 2) = 0
           WHEN 'weekdays'  THEN EXTRACT(ISODOW FROM d)::smallint = ANY(s.weekdays)
         END
$$;

-- Create the day's delivery rows for every active subscription of a partner.
-- Idempotent: existing rows (including customer skips) are left as they are.
CREATE OR REPLACE FUNCTION generate_deliveries(p_partner UUID, p_date DATE) RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE n INTEGER;
BEGIN
  INSERT INTO deliveries (subscription_id, user_id, partner_id, member_id, route_id, address_id,
                          delivery_date, slot_id, tier, jars, status, handover_code_hash, qr_nonce)
  SELECT s.id, s.user_id, s.partner_id,
         (SELECT m.id FROM partner_members m WHERE m.route_id = sc.route_id AND m.is_active LIMIT 1),
         sc.route_id, s.address_id, p_date, sc.slot_id, s.tier,
         LEAST(sc.jars_per_delivery, s.jars_total - s.jars_used),
         'scheduled', '', encode(gen_random_bytes(12), 'hex')
  FROM subscriptions s
  JOIN LATERAL (SELECT * FROM schedules x WHERE x.subscription_id = s.id
                AND x.effective_from <= p_date AND (x.effective_to IS NULL OR x.effective_to >= p_date)
                ORDER BY x.effective_from DESC, x.created_at DESC LIMIT 1) sc ON true
  WHERE s.partner_id = p_partner
    AND s.status = 'active'
    AND p_date BETWEEN s.starts_on AND s.ends_on
    AND s.jars_used < s.jars_total
    AND schedule_due(sc, p_date)
    AND NOT EXISTS (SELECT 1 FROM subscription_pauses ps WHERE ps.subscription_id = s.id AND ps.cancelled_at IS NULL
                    AND p_date BETWEEN ps.from_date AND ps.to_date)
  ON CONFLICT (subscription_id, delivery_date) WHERE subscription_id IS NOT NULL DO NOTHING;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- Move partner earnings out of Processing once the issue window has passed.
CREATE OR REPLACE FUNCTION release_partner_earnings() RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE n INTEGER;
BEGIN
  UPDATE partner_ledger l SET state = 'available'
  WHERE l.state = 'processing' AND l.available_at IS NOT NULL AND l.available_at <= now()
    AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.delivery_id = l.delivery_id AND t.status IN ('open','partner_responded','escalated'));
  GET DIAGNOSTICS n = ROW_COUNT;
  UPDATE deliveries SET status = 'completed'
  WHERE status = 'delivered' AND issue_window_ends_at <= now()
    AND NOT EXISTS (SELECT 1 FROM tickets t WHERE t.delivery_id = deliveries.id AND t.status IN ('open','partner_responded','escalated'));
  RETURN n;
END $$;

-- Expire partner requests that were not answered in time.
CREATE OR REPLACE FUNCTION expire_partner_requests() RETURNS INTEGER LANGUAGE plpgsql AS $$
DECLARE n INTEGER;
BEGIN
  WITH x AS (
    UPDATE partner_connections SET status = 'expired', responded_at = now()
    WHERE status = 'requested' AND respond_by < now() RETURNING order_id
  )
  UPDATE orders o SET status = 'cancelled' FROM x WHERE o.id = x.order_id AND o.status = 'created';
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $$;

-- Demo login uses a 4-digit code like the client's screens.
UPDATE settings SET value = '4' WHERE key = 'otp_length';
