-- Cities where JalLink runs. Someone who puts their pin elsewhere is offered the waitlist instead of
-- an address form; the waitlist keeps their city so the team can see where people ask for JalLink.
INSERT INTO settings(key, value, label, grp)
  SELECT 'launched_cities', to_jsonb(ARRAY[coalesce((SELECT value #>> '{}' FROM settings WHERE key = 'city'), 'Surat')]), 'Cities where JalLink runs (elsewhere people join the waitlist)', 'general'
  WHERE NOT EXISTS (SELECT 1 FROM settings WHERE key = 'launched_cities');
ALTER TABLE waitlist ADD COLUMN IF NOT EXISTS city TEXT;
