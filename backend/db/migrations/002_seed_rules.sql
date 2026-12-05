-- Default rules. The admin web changes these rows; the apps read them through the API.
INSERT INTO settings(key, value, description) VALUES
 ('instant_discount_pct',      '5',        'Instant flat discount % offered at checkout'),
 ('referral_credit_pct',       '5',        'Credit % the referrer earns from the buyer''s plan price'),
 ('referral_give_slots',       '3',        'GIVE slots every new user starts with'),
 ('referral_take_slots',       '10',       'TAKE slots every new user starts with'),
 ('referral_invite_expiry_days','7',       'Days before an unanswered invite expires and frees the slot'),
 ('credit_allowed_with_instant','true',    'Can earned credit be used together with the instant discount'),
 ('credit_release_rule',       '"first_delivery"', 'When pending referral credit becomes available'),
 ('premium_from_floor',        '2',        'Floor from which Premium rates apply'),
 ('daily_cutoff_time',         '"20:00"',  'Last time to change tomorrow''s delivery'),
 ('issue_window_hours',        '3',        'Hours a customer can report a problem after delivery; also partner earning hold'),
 ('partner_issue_response_hours','2',      'Hours before an unanswered issue escalates to support'),
 ('max_pause_days_per_plan',   '15',       'Pause limit per plan; validity extends by paused days'),
 ('unused_jars_on_expiry',     '"expire"', 'expire | carry_over'),
 ('cancellation_fee_paise',    '0',        'Fee deducted from cancellation refunds'),
 ('bulk_min_jars',             '5',        'Minimum jars in a bulk order'),
 ('partner_referral_bonus_paise','100000', 'Bonus for referring a delivery partner (₹1,000)'),
 ('partner_referral_required_days','15',   'Eligible working days the referred partner must complete'),
 ('partner_referral_deadline_days','60',   'Days after joining to complete them'),
 ('eligible_day_min_cans',     '20',       'Cans delivered for a day to count as eligible'),
 ('behind_threshold_pct',      '15',       'Rider is BEHIND when this % below expected pace'),
 ('withdraw_min_paise',        '50000',    'Minimum partner withdrawal (₹500)'),
 ('withdraw_fee_paise',        '0',        'Fee per withdrawal'),
 ('bank_change_cooldown_hours','24',       'Withdrawals blocked after bank account change'),
 ('otp_length',                '6',        'OTP digits'),
 ('otp_ttl_seconds',           '300',      'OTP validity'),
 ('otp_max_attempts',          '5',        'Wrong attempts before lock');

INSERT INTO partner_tiers(name, rank, min_cans_per_month, consecutive_months, reward_amount, perks) VALUES
 ('Silver',   1,    0, 1,      0, '[]'),
 ('Gold',     2, 5100, 1, 150000, '["gold_badge"]'),
 ('Platinum', 3, 5100, 3, 500000, '["priority_new_customers","platinum_badge"]');

INSERT INTO plan_catalog(name, jar_count, validity_days, sort_order) VALUES
 ('11 jars', 11, 45, 1), ('18 jars', 18, 45, 2), ('27 jars', 27, 45, 3);

INSERT INTO partner_pay_rates(tier, amount_per_can) VALUES ('standard', 2200), ('premium', 2500);

INSERT INTO business_categories(name, icon, sort_order) VALUES
 ('Electrician','bolt',1),('Grocery & daily needs','basket',2),('Embroidery','needle',3),('Diamond','diamond',4),
 ('Embroidery tools','sew',5),('Fashion & clothing','shirt',6),('Mobile & accessories','mobile',7),
 ('Interior & furniture','sofa',8),('Hardware & tools','wrench',9),('Automobile service','car',10),
 ('Beauty & salon','scissors',11),('Education & classes','cap',12),('Events & decoration','spark',13),
 ('Real estate','home',14),('Travel & tours','plane',15),('Other business','dots',99);

INSERT INTO admin_roles(name, permissions) VALUES
 ('super_admin', '{*}'),
 ('operations',  '{partners.*,deliveries.*,zones.*,tickets.*,users.read}'),
 ('finance',     '{orders.read,payments.*,refunds.*,payouts.*,ledger.*,settings.read}'),
 ('support',     '{tickets.*,users.read,deliveries.read,business.moderate}'),
 ('growth',      '{discounts.*,tiers.*,settings.referral,broadcasts.*}');
