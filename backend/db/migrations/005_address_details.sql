-- Address details the new address screens collect: the street (from the map, editable) and a short
-- note for the delivery partner ("Call at the gate").
ALTER TABLE customers ADD COLUMN IF NOT EXISTS road text;
ALTER TABLE customers ADD COLUMN IF NOT EXISTS delivery_note text;
