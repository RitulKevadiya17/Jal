-- Business details shown on the public pages (privacy, terms, contact). Filled in from the admin web.
INSERT INTO settings(key, value, label, grp) VALUES
 ('business_name',      '"JalLink"', 'Business name (as registered)', 'business'),
 ('business_address',   '""', 'Registered address', 'business'),
 ('business_gstin',     '""', 'GSTIN (if registered)', 'business'),
 ('support_email',      '""', 'Support email', 'business'),
 ('grievance_name',     '""', 'Grievance officer name', 'business'),
 ('grievance_email',    '""', 'Grievance officer email', 'business'),
 ('policies_updated',   '"2026-12-25"', 'Policies last updated (YYYY-MM-DD)', 'business')
ON CONFLICT (key) DO NOTHING;
